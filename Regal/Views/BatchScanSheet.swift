import SwiftData
import SwiftUI

struct ScanLogEntry: Identifiable {
    enum State { case searching, added, duplicate, unknown }
    let id = UUID()
    let code: String
    var title = ""
    var detail = ""
    var state: State = .searching
    var cover: Data?
}

/// Serien-Scan: Die Kamera läuft durchgehend. Jeder erkannte Strichcode wird ohne Rückfrage gesucht
/// und einsortiert. Oben siehst du das Protokoll, unten kannst du jederzeit „Fertig“ drücken.
struct BatchScanSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var existing: [Item]
    var startAsWishlist = false
    var onAdded: (Item) -> Void

    @StateObject private var scanner = ScannerModel()
    @State private var log: [ScanLogEntry] = []
    @State private var kindFilter: MediaKind?
    @State private var asWishlist = false
    @State private var skipDuplicates = true
    @State private var keepUnknown = true
    @State private var queue: [(UUID, String)] = []
    @State private var draining = false
    @State private var sessionCodes = Set<String>()
    private let lookup = LookupService()

    private var addedCount: Int { log.filter { $0.state == .added || $0.state == .unknown && keepUnknown }.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Picker("Typ", selection: $kindFilter) {
                    Text("Typ automatisch").tag(MediaKind?.none)
                    ForEach(MediaKind.allCases) { Text($0.singular).tag(MediaKind?.some($0)) }
                }
                .frame(width: 200)
                Toggle("Wunschliste", isOn: $asWishlist)
                Toggle("Duplikate überspringen", isOn: $skipDuplicates)
                Toggle("Unbekannte anlegen", isOn: $keepUnknown)
                    .help("Nicht gefundene Codes werden als „Unbekannt“ angelegt und können später ergänzt werden.")
            }
            .toggleStyle(.checkbox)
            .padding()

            cameraPane.frame(height: 250)

            if log.isEmpty {
                ContentUnavailableView("Bereit", systemImage: "barcode.viewfinder",
                                       description: Text("Halte nacheinander Strichcodes vor die Kamera. Alles wird automatisch hinzugefügt."))
                    .frame(maxHeight: .infinity)
            } else {
                List(log) { entry in
                    HStack(spacing: 12) {
                        thumbnail(entry)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title.isEmpty ? entry.code : entry.title).lineLimit(1)
                            Text(entry.detail.isEmpty ? String(localized: "Suche …") : entry.detail)
                                .font(.caption).foregroundStyle(color(entry.state)).lineLimit(2)
                        }
                        Spacer()
                        icon(entry.state)
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack {
                Text("\(addedCount) hinzugefügt").foregroundStyle(.secondary)
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 640, height: 680)
        .task {
            asWishlist = startAsWishlist
            scanner.continuous = true
            await scanner.start()
        }
        .onChange(of: scanner.lastEvent) { _, event in
            if let event { enqueue(event.code) }
        }
        .onDisappear { scanner.stop() }
    }

    // MARK: Kamera

    private var cameraPane: some View {
        Group {
            switch scanner.status {
            case .denied:
                ContentUnavailableView("Kein Kamerazugriff", systemImage: "camera.fill",
                                       description: Text("Erlaube Regal die Kamera unter Systemeinstellungen › Datenschutz & Sicherheit."))
            case .unavailable:
                ContentUnavailableView("Keine Kamera gefunden", systemImage: "video.slash")
            default:
                CameraPreview(session: scanner.session)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .bottom) { hint.padding(12) }
                    .padding(.horizontal)
            }
        }
    }

    @ViewBuilder private var hint: some View {
        let label = Label(draining ? String(localized: "Suche …") : String(localized: "Nächsten Strichcode vor die Kamera halten"), systemImage: "barcode.viewfinder")
            .font(.callout).padding(.horizontal, 12).padding(.vertical, 7)
        if #available(macOS 26.0, *) {
            label.glassEffect(.regular, in: .capsule)
        } else {
            label.background(.regularMaterial, in: .capsule)
        }
    }

    @ViewBuilder private func thumbnail(_ entry: ScanLogEntry) -> some View {
        if let data = entry.cover, let image = PlatformImage(data: data) {
            Image(platform: image).resizable().scaledToFill()
                .frame(width: 32, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.quaternary)
                .frame(width: 32, height: 42)
                .overlay { Image(systemName: "questionmark").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func icon(_ state: ScanLogEntry.State) -> some View {
        switch state {
        case .searching: ProgressView().controlSize(.small)
        case .added: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .duplicate: Image(systemName: "arrow.uturn.right.circle").foregroundStyle(.orange)
        case .unknown: Image(systemName: "questionmark.circle").foregroundStyle(.orange)
        }
    }

    private func color(_ state: ScanLogEntry.State) -> Color {
        switch state {
        case .added: .secondary
        case .searching: .secondary
        case .duplicate, .unknown: .orange
        }
    }

    // MARK: Verarbeitung (nacheinander, damit die Schnittstellen nicht überlastet werden)

    private func enqueue(_ code: String) {
        let entry = ScanLogEntry(code: code)
        log.insert(entry, at: 0)
        queue.append((entry.id, code))
        guard !draining else { return }
        draining = true
        Task { await drain() }
    }

    private func drain() async {
        while !queue.isEmpty {
            let (id, code) = queue.removeFirst()
            await process(id, code)
        }
        draining = false
    }

    private func update(_ id: UUID, _ change: (inout ScanLogEntry) -> Void) {
        if let i = log.firstIndex(where: { $0.id == id }) { change(&log[i]) }
    }

    private func process(_ id: UUID, _ code: String) async {
        if skipDuplicates, sessionCodes.contains(code) || existing.contains(where: { $0.isOwned && $0.barcode == code }) {
            let title = existing.first { $0.barcode == code }?.title ?? code
            update(id) { $0.state = .duplicate; $0.title = title; $0.detail = String(localized: "Schon im Regal – übersprungen") }
            return
        }
        guard let draft = await lookup.search(code, kind: kindFilter).first else {
            if keepUnknown {
                let item = Item(title: String(localized: "Unbekannt (\(code))"), kind: kindFilter ?? .other)
                item.barcode = Item.normalizedBarcode(code)
                item.isWishlist = asWishlist
                context.insert(item)
                try? context.save()
                sessionCodes.insert(code)
                update(id) {
                    $0.state = .unknown; $0.title = item.title
                    $0.detail = String(localized: "Nicht gefunden – als „Unbekannt“ angelegt. Später über Mehr › Fehlende Cover und Daten suchen ergänzen.")
                }
            } else {
                update(id) { $0.state = .unknown; $0.detail = String(localized: "Nicht gefunden") }
            }
            return
        }
        var cover: Data?
        if let url = draft.coverURL { cover = await lookup.coverData(from: url) }
        if cover == nil {
            cover = await CoverFinder().best(barcode: draft.barcode.isEmpty ? code : draft.barcode,
                                             query: "\(draft.title) \(draft.creator)", kind: kindFilter ?? draft.kind)
        }
        let item = Item.make(from: draft, kind: kindFilter ?? draft.kind, cover: cover)
        if item.barcode.isEmpty { item.barcode = Item.normalizedBarcode(code) }
        item.isWishlist = asWishlist
        context.insert(item)
        EasterEggs.added(item)
        try? context.save()
        sessionCodes.insert(code)
        onAdded(item)
        DonationPrompt.shared.registerScan()
        update(id) {
            $0.state = .added
            $0.title = item.title
            $0.detail = [item.creator, item.kind.singular].filter { !$0.isEmpty }.joined(separator: " · ")
            $0.cover = cover
        }
    }
}
