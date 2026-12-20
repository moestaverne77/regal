import SwiftData
import SwiftUI

struct AddItemView: View {
    enum Start { case scan, card, search, manual }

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
    @State private var scannedNumber: String?
    @State private var manual = false
    @State private var adding: UUID?
    @State private var asWishlist = false
    @State private var manualTitle = ""
    @State private var manualKind: MediaKind = .book

    var body: some View {
        NavigationStack {
            Group {
                if scanningCard {
                    ZStack(alignment: .bottom) {
                        CardScannerView(onRead: { name, number in
                            scanningCard = false
                            scannedNumber = number
                            query = name
                            Task { await runSearch() }
                        }, handle: cardHandle)
                        .ignoresSafeArea()
                        VStack(spacing: 12) {
                            Text(cardMiss ? "Kein Kartenname erkannt – näher heran, Spiegelung vermeiden." : "Karte so halten, dass der Name oben gut lesbar ist")
                                .font(.headline).multilineTextAlignment(.center)
                                .padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                            Button { cardMiss = !cardHandle.capture() } label: {
                                Label("Karte lesen", systemImage: "camera.viewfinder").font(.headline)
                                    .padding(.horizontal, 20).padding(.vertical, 12)
                                    .background(.tint, in: Capsule()).foregroundStyle(.white)
                            }
                        }
                        .padding(.bottom, 30).padding(.horizontal)
                    }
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
                        Button("Karte fotografieren", systemImage: "camera.viewfinder") { cardMiss = false; scanningCard = true }
                    }
                }
                if !scanning && !scanningCard && !manual && BarcodeScannerView.isAvailable {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Scannen", systemImage: "barcode.viewfinder") { scanning = true }
                    }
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
                }
            }
        }
    }

    private var searchForm: some View {
        List {
            Section {
                HStack {
                    TextField("Titel, EAN oder ISBN", text: $query)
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
            }
            if searched && results.isEmpty && !searching {
                Section {
                    Text(Catalogs.missingKeyHint(for: kind) ?? String(localized: "Nichts gefunden. Probiere einen anderen Begriff oder trage den Artikel von Hand ein."))
                        .foregroundStyle(.secondary)
                    Button("Von Hand eintragen", systemImage: "square.and.pencil") { manual = true; manualTitle = query }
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
                if let image = phase.image { image.resizable().scaledToFit() } else {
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
        results = await LookupService().search(q, kind: kind, cardNumber: scannedNumber)
        scannedNumber = nil
        searching = false
        searched = true
    }

    private func add(_ draft: ItemDraft) async {
        adding = draft.id
        var cover: Data?
        if let url = draft.coverURL { cover = await LookupService().coverData(from: url) }
        let item = Item.make(from: draft, kind: draft.kind, cover: cover)
        item.isWishlist = asWishlist
        context.insert(item)
        TitleCues.added(item)
        IOSDonation.shared.registerScan()
        adding = nil
        dismiss()
    }
}
