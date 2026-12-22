import AppKit
import SwiftData
import SwiftUI

struct AddItemSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var startAsWishlist = false
    var startMode: Mode = .camera
    /// Typ der geöffneten Kategorie (z. B. Sammelkarten): wird in der Suche und bei manueller Eingabe vorgewählt.
    var startKind: MediaKind?
    var onAdded: (Item) -> Void
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var existing: [Item]
    @AppStorage("rapidScan") private var rapid = false
    @State private var asWishlist = false
    @State private var borrowedFrom: String?   // nil = gehört mir
    @State private var recognized: [String] = []

    enum Mode: String, CaseIterable { case camera = "Kamera", search = "Suche", manual = "Manuell" }

    @State private var mode: Mode = .camera
    @FocusState private var focus: Field?
    private enum Field { case search, title }
    @State private var mTitle = ""
    @State private var mCreator = ""
    @State private var mPublisher = ""
    @State private var mLanguage = ""
    @State private var mYear = ""
    @State private var mBarcode = ""
    @State private var mKind: MediaKind = .book
    @State private var kindFilter: MediaKind?
    @State private var query = ""
    @State private var results: [ItemDraft] = []
    @State private var chosen: ItemDraft.ID?
    @State private var previewID: ItemDraft.ID?
    @State private var previewWait: Task<Void, Never>?
    @State private var isLoading = false
    @State private var message: String?
    @StateObject private var scanner = ScannerModel()
    private let lookup = LookupService()

    private var selectedDraft: ItemDraft? { results.first { $0.id == chosen } }

    private func duplicate(of d: ItemDraft) -> Item? {
        existing.first { e in
            e.isOwned && ((!d.barcode.isEmpty && e.barcode == d.barcode) ||
                (e.title.localizedCaseInsensitiveCompare(d.title) == .orderedSame
                 && e.creator.localizedCaseInsensitiveCompare(d.creator) == .orderedSame))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Modus", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                if mode == .camera {
                    Toggle("Schnell-Scan", isOn: $rapid).toggleStyle(.checkbox)
                        .lineLimit(1).fixedSize()
                        .help("Fügt gefundene Artikel sofort hinzu und scannt weiter")
                    Button("Text lesen", systemImage: "text.viewfinder") { scanner.readText() }
                        .labelStyle(.iconOnly)
                        .help("Titel vom Cover per Texterkennung lesen")
                }
                Spacer(minLength: 8)
                Picker("Typ", selection: $kindFilter) {
                    Text("Alle Typen").tag(MediaKind?.none)
                    ForEach(MediaKind.allCases) { Text($0.singular).tag(MediaKind?.some($0)) }
                }
                .labelsHidden()
                .frame(width: 140)
                .help("Art des Artikels")
            }
            .padding()

            if kindFilter == .card {
                Label("Sammelkarten erkennt Regal auf dem iPhone und iPad am besten: Dort liest die Kamera Name und Nummer der Karte, vergleicht dein Foto mit den Treffern und erfasst auf Wunsch viele Karten hintereinander. Dein Regal ist über iCloud auf beiden Geräten dasselbe.",
                      systemImage: "iphone.gen3.radiowaves.left.and.right")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal).padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Die Kameraansicht bleibt im Baum (nur unsichtbar): Sie abzubauen, während die Kamera noch
            // anhält, blockiert den Hauptthread (Beachball).
            ZStack {
                let showCamera = results.isEmpty && mode == .camera
                cameraPane
                    .opacity(showCamera ? 1 : 0)
                    .allowsHitTesting(showCamera)
                    .accessibilityHidden(!showCamera)
                if !results.isEmpty { resultList }
                else if mode == .search { searchPane }
                else if mode == .manual { manualPane }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let d = selectedDraft, let dup = duplicate(of: d) {
                Label("Schon im Regal: „\(dup.title)“. Du kannst es trotzdem ein zweites Mal anlegen.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange).padding(.bottom, 8)
            }
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).padding(.bottom, 8)
            }
            Divider()
            HStack {
                if !results.isEmpty {
                    Button("Neue Suche") { reset() }
                } else if message != nil {
                    Button("Manuell anlegen") { manualDraft() }
                }
                if isLoading { ProgressView().controlSize(.small) }
                Spacer()
                Toggle("Wunschliste", isOn: $asWishlist).toggleStyle(.checkbox)
                    .disabled(borrowedFrom != nil)
                    .help("Nur vormerken, nicht im Besitz")
                Toggle("Geliehen", isOn: Binding(get: { borrowedFrom != nil }, set: { borrowedFrom = $0 ? "" : nil; if $0 { asWishlist = false } }))
                    .toggleStyle(.checkbox)
                if let from = borrowedFrom {
                    TextField("von wem?", text: Binding(get: { from }, set: { borrowedFrom = $0 })).frame(width: 130)
                }
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Zum Regal hinzufügen") {
                    Task { if mode == .manual { await add(manualFieldsDraft(), close: true) } else { await add() } }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isLoading || (mode == .manual
                                        ? mTitle.trimmingCharacters(in: .whitespaces).isEmpty
                                        : selectedDraft == nil))
            }
            .padding()
        }
        .frame(width: 640, height: 540)
        .task(id: "\(mode.rawValue)-\(results.isEmpty)") {
            if mode == .camera && results.isEmpty { await scanner.start() } else { scanner.stop() }
        }
        .onChange(of: scanner.lastCode) { _, code in
            if let code { Task { await runSearch(code) } }
        }
        .onChange(of: scanner.recognizedLines) { _, lines in
            guard let lines else { return }
            if lines.isEmpty {
                message = String(localized: "Kein Text erkannt. Halte das Cover näher und gut beleuchtet vor die Kamera.")
            } else {
                recognized = Array(lines.prefix(6))
                query = lines.prefix(2).joined(separator: " ")
                mode = .search
                Task { await runSearch(query) }
            }
        }
        .onAppear {
            asWishlist = startAsWishlist; mode = startMode
            if let startKind, kindFilter == nil { kindFilter = startKind; mKind = startKind }
            focusField()
        }
        .onChange(of: mode) { _, _ in focusField() }
        .onDisappear { scanner.stop() }
    }

    // MARK: Panes

    private var cameraPane: some View {
        Group {
            switch scanner.status {
            case .denied:
                ContentUnavailableView {
                    Label("Kein Kamerazugriff", systemImage: "camera.fill")
                } description: {
                    Text("Erlaube Regal den Zugriff in den Systemeinstellungen unter Datenschutz & Sicherheit › Kamera.")
                } actions: {
                    Button("Systemeinstellungen öffnen") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                    }
                    Button("Stattdessen suchen") { mode = .search }
                }
            case .unavailable:
                ContentUnavailableView("Keine Kamera gefunden", systemImage: "video.slash",
                                       description: Text("Nutze die Suche per Titel, EAN oder ISBN."))
            default:
                CameraPreview(session: scanner.session)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .bottom) { hint.padding(14) }
                    .overlay(alignment: .topTrailing) {
                        CameraMenu(scanner: scanner)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.regularMaterial, in: .capsule)
                            .padding(10)
                    }
                    .padding(.horizontal)
            }
        }
    }

    @ViewBuilder private var hint: some View {
        let label = Label(isLoading ? String(localized: "Suche …") : String(localized: "Strichcode scannen – oder „Text lesen“"), systemImage: "barcode.viewfinder")
            .font(.callout)
            .padding(.horizontal, 12).padding(.vertical, 7)
        // Kompaktes, schwebendes Steuerelement über Medien: legitimer Einsatz von Glas.
        if #available(macOS 26.0, *) {
            label.glassEffect(.regular, in: .capsule)
        } else {
            label.background(.regularMaterial, in: .capsule)
        }
    }

    private var searchPane: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "magnifyingglass").font(.system(size: 36)).foregroundStyle(.secondary)
            TextField("Titel, EAN oder ISBN", text: $query)
                .focused($focus, equals: .search)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 360)
                .onSubmit { Task { await runSearch(query) } }
            Button("Suchen") { Task { await runSearch(query) } }
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || isLoading)
            if !recognized.isEmpty {
                VStack(spacing: 4) {
                    Text("Erkannter Text – Zeile als Suchbegriff wählen:").font(.caption).foregroundStyle(.secondary)
                    ForEach(recognized, id: \.self) { line in
                        Button(line) { query = line; Task { await runSearch(line) } }.buttonStyle(.link).lineLimit(1)
                    }
                }
            }
            Spacer()
        }
    }

    private var resultList: some View {
        List(results, selection: $chosen) { draft in
            HStack(spacing: 12) {
                AsyncImage(url: draft.coverURL) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Rectangle().fill(.quaternary).overlay { Image(systemName: draft.kind.symbol).foregroundStyle(.secondary) } }
                }
                .frame(width: 40, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.title).lineLimit(2)
                    Text([draft.creator, draft.year.map(String.init), kindFilter?.singular ?? draft.kind.singular]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if duplicate(of: draft) != nil {
                        Label("Bereits im Regal", systemImage: "exclamationmark.triangle").font(.caption2).foregroundStyle(.orange)
                    } else {
                        Text(draft.source).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
            .tag(draft.id)
            .onHover { inside in
                previewWait?.cancel()
                guard inside, draft.coverURL != nil else { if previewID == draft.id { previewID = nil }; return }
                previewWait = Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    if !Task.isCancelled { previewID = draft.id }
                }
            }
            .popover(isPresented: Binding(get: { previewID == draft.id }, set: { if !$0, previewID == draft.id { previewID = nil } }),
                     arrowEdge: .trailing) {
                RemoteCoverPreview(url: draft.coverURL, aspect: draft.kind.coverAspect, height: 640).padding(10)
            }
        }
        .listStyle(.inset)
        .onKeyPress(.space) {
            guard let chosen else { return .ignored }
            previewID = previewID == chosen ? nil : chosen
            return .handled
        }
    }

    // MARK: Aktionen

    private func runSearch(_ text: String) async {
        isLoading = true; message = nil
        let found = await lookup.search(text, kind: kindFilter)
        isLoading = false
        if found.isEmpty {
            query = text
            message = Catalogs.missingKeyHint(for: kindFilter)
                ?? String(localized: "Nichts gefunden. Prüfe die Eingabe oder lege den Artikel manuell an.")
            if mode == .camera { mode = .search }
        } else if rapid, mode == .camera, let first = found.first, duplicate(of: first) == nil {
            await add(first, close: false)
        } else {
            results = found
            chosen = found.first?.id
        }
    }

    private func reset(message newMessage: String? = nil) {
        results = []; chosen = nil; message = newMessage
        if mode == .camera { Task { await scanner.start() } }
    }

    private var manualPane: some View {
        Form {
            Picker("Art", selection: $mKind) {
                ForEach(MediaKind.allCases) { Text($0.singular).tag($0) }
            }
            TextField("Titel", text: $mTitle).focused($focus, equals: .title)
            TextField(mKind == .book ? String(localized: "Autor") : String(localized: "Künstler / Hersteller"), text: $mCreator)
            TextField("Verlag / Label", text: $mPublisher)
            Picker("Sprache", selection: $mLanguage) {
                Text("Keine Angabe").tag("")
                Section { ForEach(Languages.frequent) { Text($0.name).tag($0.code) } }
                Section { ForEach(Languages.all) { Text($0.name).tag($0.code) } }
            }
            TextField("Jahr", text: $mYear)
            TextField("EAN / ISBN (optional)", text: $mBarcode)
            Text("Ein Cover wird automatisch gesucht, sobald du Titel oder Code angegeben hast. Eigene Bilder kannst du später auf das Cover im Infobereich ziehen.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .padding(.horizontal)
    }

    private func manualFieldsDraft() -> ItemDraft {
        var d = ItemDraft(title: mTitle.trimmingCharacters(in: .whitespaces), kind: mKind)
        d.creator = mCreator.trimmingCharacters(in: .whitespaces)
        d.publisher = mPublisher.trimmingCharacters(in: .whitespaces)
        d.language = mLanguage
        d.year = Int(mYear.trimmingCharacters(in: .whitespaces))
        d.barcode = mBarcode.filter(\.isNumber)
        d.source = String(localized: "Manuell")
        kindFilter = mKind
        return d
    }

    /// Cursor direkt ins passende Feld, damit man sofort lostippen kann.
    private func focusField() {
        let target: Field? = mode == .search ? .search : mode == .manual ? .title : nil
        // Das Feld entsteht erst mit dem Moduswechsel, deshalb einen Moment später fokussieren.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focus = target }
    }

    private func manualDraft() {
        var d = ItemDraft(title: query, kind: kindFilter ?? .other)
        if query.allSatisfy(\.isNumber) { d.title = ""; d.barcode = query }
        d.source = String(localized: "Manuell")
        results = [d]; chosen = d.id; message = nil
    }

    private func add() async {
        guard let draft = selectedDraft else { return }
        await add(draft, close: true)
    }

    private func add(_ draft: ItemDraft, close: Bool) async {
        isLoading = true
        var cover: Data?
        if let url = draft.coverURL { cover = await lookup.coverData(from: url) }
        if cover == nil {
            cover = await CoverFinder().best(barcode: draft.barcode, query: "\(draft.title) \(draft.creator)", kind: kindFilter ?? draft.kind)
        }
        let item = Item.make(from: draft, kind: kindFilter ?? draft.kind, cover: cover)
        item.isWishlist = asWishlist
        if let from = borrowedFrom {
            item.isBorrowed = true
            item.borrowedFrom = from.trimmingCharacters(in: .whitespaces)
            item.borrowedAt = .now
            item.borrowedDue = Calendar.current.date(byAdding: .day, value: 28, to: .now)
            Reminders.requestAuthorization()
            Reminders.scheduleBorrowed(item)
        }
        if item.title.isEmpty { item.title = String(localized: "Ohne Titel") }
        context.insert(item)
        TrackList.fetchIfNeeded(item)
        TitleCues.added(item)
        try? context.save()
        onAdded(item)
        if mode == .camera { DonationPrompt.shared.registerScan() }
        isLoading = false
        if close { dismiss() } else { reset(message: String(localized: "✓ „\(item.title)“ hinzugefügt – nächsten Code scannen")) }
    }
}
