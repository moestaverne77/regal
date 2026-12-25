import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Ein Artikel, wie ihn andere sehen dürfen: per AirDrop verschickt oder in einer iCloud-Freigabe.
/// Bewusst nicht das Backup-Format: Preise, Standort, Notizen, Tags, Verleih und Verkaufsdaten gehören nicht hierher.
struct SharedItem: Codable, Identifiable, Hashable, Sendable {
    var uid: String
    var title: String
    var kind: String
    var creator: String?
    var genre: String?
    var publisher: String?
    var barcode: String?
    var discogsID: Int?
    var year: Int?
    var pageCount: Int?
    var summary: String?
    var language: String?
    var tracklist: String?
    var series: String?
    var seriesNumber: Double?
    /// Nur in Dateien; in der iCloud-Freigabe liegt das Cover als eigene Anlage daneben.
    var cover: Data?
    var hasCover: Bool?
    /// Nur in der iCloud-Freigabe: gerade verliehen (ohne Namen).
    var lent: Bool?

    var id: String { uid }
    var mediaKind: MediaKind { MediaKind(rawValue: kind) ?? .other }

    init(_ item: Item) {
        func text(_ s: String) -> String? { s.isEmpty ? nil : s }
        uid = item.uid
        title = item.title
        kind = item.kindRaw
        creator = text(item.creator)
        genre = text(item.genre)
        publisher = text(item.publisher)
        barcode = text(item.barcode)
        discogsID = item.discogsID
        year = item.year
        pageCount = item.pageCount
        summary = text(item.summary)
        language = text(item.language)
        tracklist = text(item.tracklist)
        series = text(item.series)
        seriesNumber = item.seriesNumber
    }

    /// Neuer Artikel für die eigene Sammlung, mit eigener Kennung.
    func makeItem(cover data: Data?) -> Item {
        let item = Item(title: title, kind: mediaKind)
        item.creator = creator ?? ""
        item.genre = genre ?? ""
        item.publisher = publisher ?? ""
        item.barcode = Item.normalizedBarcode(barcode ?? "")
        item.discogsID = discogsID
        item.year = year
        item.pageCount = pageCount
        item.summary = summary ?? ""
        item.language = language ?? ""
        item.tracklist = tracklist ?? ""
        item.series = series ?? ""
        item.seriesNumber = seriesNumber
        // `compress` liefert nil, wenn die fremden Daten kein Bild sind.
        item.coverData = data.flatMap { CoverImage.compress($0) }
        return item
    }

    func matches(_ query: String) -> Bool {
        [title, creator, genre, publisher, series, barcode].compactMap { $0 }
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

/// Erkennt, was schon in der eigenen Sammlung (oder auf der Wunschliste) steht.
struct SharedMatcher {
    private var barcodes: Set<String> = []
    private var names: Set<String> = []

    init(_ existing: [Item]) {
        for i in existing {
            if !i.barcode.isEmpty { barcodes.insert(i.barcode) }
            names.insert(Self.name(i.kindRaw, i.title, i.creator))
        }
    }

    private static func name(_ kind: String, _ title: String, _ creator: String) -> String {
        [kind, title, creator].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.joined(separator: "|")
    }

    func knows(_ s: SharedItem) -> Bool {
        if let b = s.barcode, !b.isEmpty, barcodes.contains(Item.normalizedBarcode(b)) { return true }
        return names.contains(Self.name(s.kind, s.title, s.creator ?? ""))
    }
}

/// Die Datei, die per AirDrop, Nachrichten oder Mail verschickt wird.
struct SharedPackage: Codable {
    static let fileExtension = "regalitems"
    private static let formatName = "regal-items"
    private static let maxBytes = 300 * 1_048_576

    var format = SharedPackage.formatName
    var version = 1
    var items: [SharedItem]

    enum Failure: LocalizedError {
        case unreadable, newer
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "Die Datei enthält keine lesbaren Regal-Artikel.")
            case .newer: String(localized: "Die Datei stammt aus einer neueren Version von Regal. Bitte aktualisiere die App.")
            }
        }
    }

    static func read(_ url: URL) throws -> [SharedItem] {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes else { throw Failure.unreadable }
        let data = try Data(contentsOf: url)
        guard let package = try? JSONDecoder().decode(SharedPackage.self, from: data), package.format == formatName else {
            throw Failure.unreadable
        }
        guard package.version == 1 else { throw Failure.newer }
        var seen = Set<String>()
        let items = package.items.filter { !$0.title.isEmpty && seen.insert($0.uid).inserted }
        guard !items.isEmpty else { throw Failure.unreadable }
        return items
    }

    /// Schreibt die Datei in einen eigenen temporären Ordner und liefert ihren Ort.
    @MainActor static func write(_ items: [Item]) throws -> URL {
        let shared = items.map { item in
            var s = SharedItem(item)
            s.cover = item.coverData.flatMap { CoverImage.compress($0, maxSide: 480) }
            return s
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Senden", isDirectory: true)
        removeOld(in: root)
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(fileName(items)).appendingPathExtension(fileExtension)
        try JSONEncoder().encode(SharedPackage(items: shared)).write(to: url, options: .atomic)
        return url
    }

    @MainActor private static func fileName(_ items: [Item]) -> String {
        let raw = items.count == 1 ? items[0].title : String(localized: "Regal – \(items.count) Artikel")
        let clean = raw.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters))
            .joined(separator: " ").trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return clean.isEmpty ? "Regal" : String(clean.prefix(80))
    }

    /// Frühere Dateien aufräumen; jüngere bleiben, falls die Übertragung noch läuft.
    private static func removeOld(in root: URL) {
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if created < Date.now.addingTimeInterval(-3600) { try? fm.removeItem(at: url) }
        }
    }
}

struct IncomingItems: Identifiable {
    let id = UUID()
    let items: [SharedItem]
}

/// Was von außen hereinkommt und gezeigt werden soll: empfangene Artikel und Meldungen rund ums Teilen.
@MainActor @Observable
final class ShareInbox {
    static let shared = ShareInbox()
    var incoming: IncomingItems?
    var notice: String?

    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == SharedPackage.fileExtension
    }

    func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { incoming = IncomingItems(items: try SharedPackage.read(url)) } catch { notice = error.localizedDescription }
        // iOS legt per AirDrop empfangene Dateien als Kopie im Eingangsordner der App ab.
        #if os(iOS)
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
        #endif
    }
}

/// Regal im App Store, für alle, die die App noch nicht haben (Mac, iPhone und iPad; ohne Land, damit überall der richtige Store kommt).
enum AppStoreLink {
    static let url = URL(string: "https://apps.apple.com/app/id6843759386")!
    static var hint: String { String(localized: "Zum Öffnen brauchst du die kostenlose App Regal ab Version 1.4: \(url.absoluteString)") }
}

#if os(iOS)
/// Hängt bei Nachrichten und Mail den Link zur App an. AirDrop bekommt nur die Datei.
private final class AppHintSource: NSObject, UIActivityItemSource {
    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { AppStoreLink.hint }
    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? {
        type == .message || type == .mail ? AppStoreLink.hint : nil
    }
}
#endif

/// Öffnet das Teilen-Menü des Systems (AirDrop, Nachrichten, Mail …) mit den Artikeln als Datei.
@MainActor
enum ItemSender {
    #if canImport(AppKit)
    private static var picker: NSSharingServicePicker?
    #endif

    static func send(_ items: [Item]) {
        guard !items.isEmpty else { return }
        let url: URL
        do { url = try SharedPackage.write(items) } catch {
            ShareInbox.shared.notice = error.localizedDescription
            return
        }
        // Erst das Menü schließen lassen, aus dem der Befehl kam.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { present(url) }
    }

    #if canImport(AppKit)
    private static func present(_ url: URL) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView else { return }
        var point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if !view.bounds.contains(point) { point = NSPoint(x: view.bounds.midX, y: view.bounds.midY) }
        let p = NSSharingServicePicker(items: [url])
        picker = p
        p.show(relativeTo: NSRect(x: point.x, y: point.y, width: 1, height: 1), of: view, preferredEdge: .minY)
    }
    #else
    private static func present(_ url: URL) {
        TopController.present(UIActivityViewController(activityItems: [url, AppHintSource()], applicationActivities: nil))
    }
    #endif
}

#if os(iOS)
@MainActor
enum TopController {
    /// Zeigt ein UIKit-Fenster über allem, was gerade offen ist; auf dem iPad als Popover in der Mitte.
    static func present(_ controller: UIViewController) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        if let pop = controller.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        top.present(controller, animated: true)
    }
}
#endif
