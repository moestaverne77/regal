import SwiftData
import SwiftUI

struct AddItemView: View {
    enum Start { case scan, card, search, manual, album }

    let start: Start
    var wishlist = false
    /// Typ der geöffneten Kategorie: wird in der Suche und bei manueller Eingabe vorgewählt.
    var startKind: MediaKind?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var kind: MediaKind?
    @State private var results: [ItemDraft] = []
    @State private var searching = false
    @State private var searched = false
    @State private var scanning = false
    @State private var scanningCard = false
    @State private var cardHandle = CardScannerView.Handle()
    @State private var cardMiss = false
    @State private var cardFail = false
    @State private var recognizing = false
    @State private var ocrLines: [String] = []
    /// Eigenes Foto für Treffer, zu denen die Datenbank kein Bild hat.
    @State private var cardPhotos: [UUID: Data] = [:]
    @State private var serial = false
    @State private var pending: [ItemDraft] = []
    @State private var collecting = 0
    @State private var manual = false
    @State private var albumPhoto = false
    @State private var adding: UUID?
    @State private var asWishlist = false
    @State private var manualTitle = ""
    @State private var manualKind: MediaKind = .book

    var body: some View {
        NavigationStack {
            Group {
                if scanningCard {
                    ZStack(alignment: .bottom) {
                        CardScannerView(handle: cardHandle, closeUp: true)
                            .ignoresSafeArea()
                        VStack(spacing: 12) {
                            Text(cardFail ? "Das Foto konnte nicht aufgenommen werden. Prüfe den Kamera-Zugriff in den iOS-Einstellungen und versuche es noch einmal."
                                 : cardMiss ? "Nichts gefunden. Karte näher heran, Spiegelungen vermeiden und noch einmal aufnehmen."
                                 : (serial ? "Eine Karte nach der anderen fotografieren. Regal sammelt die Treffer."
                                    : "Die ganze Karte ins Bild legen und aufnehmen. Antippen stellt scharf, mit zwei Fingern zoomst du."))
                                .font(.headline).multilineTextAlignment(.center)
                                .padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                            if serial && !pending.isEmpty {
                                Label(String(localized: "\(pending.count) Karten gesammelt"), systemImage: "square.stack")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(8).background(.regularMaterial, in: Capsule())
                            }
                            Toggle("Serienmodus", isOn: $serial)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.regularMaterial, in: Capsule()).fixedSize()
                            Button { Task { await takeCardPhoto() } } label: {
                                Label("Foto aufnehmen", systemImage: "camera.circle.fill").font(.headline)
                                    .padding(.horizontal, 20).padding(.vertical, 12)
                                    .background(.tint, in: Capsule()).foregroundStyle(.white)
                            }
                            .disabled(recognizing)
                        }
                        .padding(.bottom, 30).padding(.horizontal)
                        if recognizing {
                            VStack(spacing: 10) {
                                ProgressView().controlSize(.large)
                                Text("Karte wird gelesen …").font(.headline)
                            }
                            .padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                            .frame(maxHeight: .infinity)
                        }
                    }
                    .onAppear { cardHandle.start(closeUp: true) }
                    .onDisappear { cardHandle.stop() }
                } else if scanning {
                    ZStack(alignment: .bottom) {
                        BarcodeScannerView { code in
                            scanning = false
                            query = code
                            Task { await runSearch() }
                        }
                        .ignoresSafeArea()
                        Text("Strichcode vor die Kamera halten")
                            .font(.headline).padding(10).background(.regularMaterial, in: Capsule()).padding(.bottom, 30)
                    }
                } else if manual {
                    manualForm
                } else {
                    searchForm
                }
            }
            .navigationTitle(manual ? String(localized: "Von Hand eintragen") : String(localized: "Hinzufügen"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                if scanningCard {
                    ToolbarItem(placement: .primaryAction) { Button("Fertig") { scanningCard = false } }
                }
                if !scanning && !scanningCard && !manual && CardScannerView.isAvailable {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Karte fotografieren", systemImage: "camera.viewfinder") { cardMiss = false; kind = .card; scanningCard = true }
                    }
                }
                if !scanning && !scanningCard && !manual && BarcodeScannerView.isAvailable {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Scannen", systemImage: "barcode.viewfinder") { scanning = true }
                    }
                }
            }
            .fullScreenCover(isPresented: $albumPhoto) {
                AlbumPhotoView(kind: kind == .cd ? .cd : .lp) { draft in
                    albumPhoto = false
                    await add(draft)
                }
            }
            .onAppear {
                asWishlist = wishlist
                if let startKind, kind == nil { kind = startKind; manualKind = startKind }
                switch start {
                case .scan: scanning = BarcodeScannerView.isAvailable
                case .card: scanningCard = CardScannerView.isAvailable; if kind == nil { kind = .card }
                case .manual: manual = true
                case .search: break
                case .album: if kind == nil { kind = .lp }; albumPhoto = CardScannerView.isAvailable
                }
            }
        }
    }

    private var searchForm: some View {
        List {
            if !pending.isEmpty {
                Section("Gesammelte Karten (\(pending.count))") {
                    ForEach(pending) { d in row(d) }
                        .onDelete { pending.remove(atOffsets: $0) }
                    Button("Alle \(pending.count) hinzufügen", systemImage: "plus.circle.fill") { Task { await addPending() } }
                        .disabled(adding != nil)
                }
            }
            Section {
                HStack {
                    TextField("Titel, EAN, ISBN oder Katalognr.", text: $query)
                        .submitLabel(.search)
                        .onSubmit { Task { await runSearch() } }
                    if searching { ProgressView() }
                }
                Picker("Typ", selection: $kind) {
                    Text("Alle Typen").tag(MediaKind?.none)
                    ForEach(MediaKind.allCases) { Text($0.title).tag(MediaKind?.some($0)) }
                }
                Toggle("Auf die Wunschliste", isOn: $asWishlist)
                Button("Suchen", systemImage: "magnifyingglass") { Task { await runSearch() } }
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                if (kind == nil || kind == .lp || kind == .cd) && CardScannerView.isAvailable {
                    Button("Platte fotografieren", systemImage: "camera.viewfinder") { albumPhoto = true }
                }
            }
            if searched && results.isEmpty && !searching {
                Section {
                    Text(Catalogs.missingKeyHint(for: kind) ?? String(localized: "Nichts gefunden. Probiere einen anderen Begriff oder trage den Artikel von Hand ein."))
                        .foregroundStyle(.secondary)
                    Button("Von Hand eintragen", systemImage: "square.and.pencil") { manual = true; manualTitle = query }
                }
            }
            if searched && results.isEmpty && !searching && !ocrLines.isEmpty {
                Section("Erkannter Text – tippe eine Zeile als Suchbegriff") {
                    ForEach(Array(ocrLines.enumerated()), id: \.offset) { _, line in
                        Button(line) { query = line; kind = .card; Task { await runSearch() } }
                    }
                }
            }
            if !results.isEmpty {
                Section("Treffer") {
                    ForEach(results) { draft in
                        Button { Task { await add(draft) } } label: { row(draft) }
                            .buttonStyle(.plain)
                            .disabled(adding != nil)
                            .contextMenu {
                                Button("Hinzufügen", systemImage: "plus.circle") { Task { await add(draft) } }
                            } preview: {
                                RemoteCoverPreview(url: draft.coverURL, aspect: draft.kind.coverAspect, height: 460).padding(8)
                            }
                    }
                }
            }
        }
    }

    private func row(_ d: ItemDraft) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: d.coverURL) { phase in
                if let image = phase.image { image.resizable().scaledToFit() }
                else if let own = cardPhotos[d.id].flatMap(UIImage.init(data:)) { Image(uiImage: own).resizable().scaledToFit() } else {
                    Image(systemName: d.kind.symbol).foregroundStyle(.secondary)
                }
            }
            .frame(width: 44, height: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title).lineLimit(2)
                Text([d.creator, d.year.map(String.init) ?? "", d.kind.singular].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if !d.source.isEmpty { Text(d.source).font(.caption2).foregroundStyle(.tertiary) }
            }
            Spacer()
            if adding == d.id { ProgressView() } else { Image(systemName: "plus.circle").foregroundStyle(Color.accentColor) }
        }
    }

    private var manualForm: some View {
        Form {
            TextField("Titel", text: $manualTitle)
            Picker("Typ", selection: $manualKind) {
                ForEach(MediaKind.allCases) { Text($0.singular).tag($0) }
            }
            Toggle("Auf die Wunschliste", isOn: $asWishlist)
            Button("Hinzufügen") {
                let item = Item(title: manualTitle.trimmingCharacters(in: .whitespaces), kind: manualKind)
                item.isWishlist = asWishlist
                context.insert(item)
                dismiss()
            }
            .disabled(manualTitle.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        results = await LookupService().search(q, kind: kind)
        searching = false
        searched = true
    }

    /// Foto aufnehmen, ganz lesen, mit mehreren Suchvarianten suchen und die Treffer nach Ähnlichkeit ordnen.
    private func takeCardPhoto() async {
        guard !recognizing else { return }
        recognizing = true
        defer { recognizing = false }
        guard let photo = await cardHandle.takePhoto() else { cardFail = true; return }
        cardFail = false
        let ocr = await CardOCRReader.read(photo)
        ocrLines = ocr.texts
        let (found, used) = await CardIdentifier.identify(ocr, photo: photo)
        let withoutCover = found.filter { $0.coverURL == nil }
        if !withoutCover.isEmpty, let cg = CardRanker.prepared(photo, cropToCard: true, maxSide: 1600),
           let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85) {
            for d in withoutCover { cardPhotos[d.id] = jpeg }
        }
        if serial {
            guard let best = found.first else { cardMiss = true; return }
            cardMiss = false
            if let last = pending.last, last.title == best.title, last.creator == best.creator { return }
            pending.append(best)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }
        scanningCard = false
        kind = .card
        query = used ?? ocr.nameCandidates.first ?? ""
        results = found
        searched = true
        cardMiss = false
    }

    private func addPending() async {
        adding = pending.first?.id
        for d in pending {
            var cover: Data?
            if let url = d.coverURL { cover = await LookupService().coverData(from: url) }
            if cover == nil { cover = cardPhotos[d.id] }
            let item = Item.make(from: d, kind: d.kind, cover: cover)
            item.isWishlist = asWishlist
            context.insert(item)
            TrackList.fetchIfNeeded(item)
            TitleCues.added(item)
            IOSDonation.shared.registerScan()
        }
        adding = nil
        pending = []
        dismiss()
    }

    private func add(_ draft: ItemDraft) async {
        adding = draft.id
        var cover: Data?
        if let url = draft.coverURL { cover = await LookupService().coverData(from: url) }
        if cover == nil { cover = cardPhotos[draft.id] }
        let item = Item.make(from: draft, kind: draft.kind, cover: cover)
        item.isWishlist = asWishlist
        context.insert(item)
        TrackList.fetchIfNeeded(item)
        TitleCues.added(item)
        IOSDonation.shared.registerScan()
        adding = nil
        dismiss()
    }
}
