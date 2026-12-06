import AppKit
import Foundation

/// Webseite und PDF-Inventar – zum Teilen, Ausdrucken oder als Nachweis für die Versicherung.
enum Publishing {
    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func thumbnail(_ data: Data?) -> String? {
        guard let data, let image = NSImage(data: data), image.size.width > 0 else { return nil }
        let height: CGFloat = 240
        let size = NSSize(width: image.size.width / image.size.height * height, height: height)
        let small = NSImage(size: size)
        small.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        small.unlockFocus()
        guard let tiff = small.tiffRepresentation,
              let jpg = NSBitmapImageRep(data: tiff)?.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
        else { return nil }
        return "data:image/jpeg;base64," + jpg.base64EncodedString()
    }

    // MARK: Webseite

    static func html(_ items: [Item], title: String = String(localized: "Mein Regal")) -> Data {
        let owned = items.filter(\.isOwned)
        var cards = ""
        for kind in MediaKind.allCases {
            let group = owned.filter { $0.kind == kind }.sorted {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            guard !group.isEmpty else { continue }
            cards += "<h2>\(esc(kind.title)) <small>\(group.count)</small></h2><div class=\"grid\">"
            for i in group {
                let img = thumbnail(i.coverData).map { "<img src=\"\($0)\" alt=\"\">" } ?? "<div class=\"ph\"></div>"
                let sub = [i.creator, i.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                cards += "<figure data-q=\"\(esc((i.title + " " + i.creator + " " + i.genre).lowercased()))\">\(img)<figcaption><b>\(esc(i.title))</b><span>\(esc(sub))</span></figcaption></figure>"
            }
            cards += "</div>"
        }
        let page = """
        <!doctype html><html lang="\(String(localized: "tpl.lang"))"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1"><title>\(esc(title))</title>
        <style>
        :root{color-scheme:light dark;font-family:-apple-system,system-ui,sans-serif}
        body{margin:0;padding:24px;max-width:1100px;margin-inline:auto}
        h1{margin:0 0 4px}h2{margin:32px 0 12px;font-size:1.2rem}h2 small{color:gray;font-weight:400}
        input{width:100%;padding:10px 12px;font-size:1rem;border-radius:10px;border:1px solid #8884;margin:12px 0}
        .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:18px}
        figure{margin:0}img,.ph{width:100%;aspect-ratio:2/3;object-fit:cover;border-radius:6px;background:#8883;display:block}
        figcaption{font-size:.8rem;margin-top:6px;display:flex;flex-direction:column}figcaption span{color:gray}
        </style></head><body>
        <h1>\(esc(title))</h1><p>\(owned.count) \(String(localized: "tpl.items")) · \(String(localized: "tpl.asof")) \(Date.now.formatted(date: .long, time: .omitted))</p>
        <input id="q" placeholder="\(String(localized: "tpl.search"))" oninput="for(const f of document.querySelectorAll('figure'))f.hidden=!f.dataset.q.includes(this.value.toLowerCase())">
        \(cards)
        </body></html>
        """
        return Data(page.utf8)
    }

    // MARK: PDF-Inventar

    static func pdf(_ items: [Item], title: String = String(localized: "Inventar – Regal")) -> Data {
        let owned = items.filter(\.isOwned).sorted {
            ($0.kind.title, $0.title.lowercased()) < ($1.kind.title, $1.title.lowercased())
        }
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }

        let margin: CGFloat = 40, lineHeight: CGFloat = 15
        let font = NSFont.systemFont(ofSize: 9), bold = NSFont.boldSystemFont(ofSize: 9)
        var y = box.height - margin
        var page = 0

        func begin() {
            page += 1
            ctx.beginPDFPage(nil)
            y = box.height - margin
            draw(title, x: margin, y: y - 12, font: .boldSystemFont(ofSize: 15))
            draw(String(localized: "Seite \(page) · \(Date.now.formatted(date: .abbreviated, time: .omitted))"), x: box.width - margin - 140, y: y - 10, font: font, color: .gray)
            y -= 34
        }
        func draw(_ text: String, x: CGFloat, y: CGFloat, font: NSFont, color: NSColor = .black, width: CGFloat = 300) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
            NSString(string: text).draw(in: NSRect(x: x, y: y, width: width, height: lineHeight),
                                        withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            NSGraphicsContext.restoreGraphicsState()
        }
        func euro(_ v: Double?) -> String { v.map { $0.formatted(.currency(code: "EUR")) } ?? "–" }

        begin()
        var lastKind: MediaKind?
        for item in owned {
            if y < margin + lineHeight * 3 { ctx.endPDFPage(); begin() }
            if item.kind != lastKind {
                lastKind = item.kind
                y -= 8
                draw(item.kind.title, x: margin, y: y, font: .boldSystemFont(ofSize: 11))
                y -= lineHeight + 2
            }
            draw(item.title, x: margin, y: y, font: font, width: 230)
            draw(item.creator, x: margin + 240, y: y, font: font, color: .darkGray, width: 150)
            draw(item.year.map(String.init) ?? "", x: margin + 400, y: y, font: font, color: .darkGray, width: 40)
            draw(euro(item.valueMedian), x: margin + 450, y: y, font: font, width: 65)
            y -= lineHeight
        }
        let total = owned.compactMap(\.valueMedian).reduce(0, +)
        if y < margin + lineHeight * 3 { ctx.endPDFPage(); begin() }
        y -= 10
        draw(String(localized: "\(owned.count) Artikel · geschätzter Gesamtwert \(euro(total))"), x: margin, y: y, font: bold, width: 500)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }
}

// MARK: Automatisches Backup

enum AutoBackup {
    private static let bookmarkKey = "backupFolderBookmark"
    private static let lastKey = "lastAutoBackup"
    static let keep = 10

    static var folder: URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    static func setFolder(_ url: URL) {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        if let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(data, forKey: bookmarkKey)
        }
    }

    static var lastRun: Date? { UserDefaults.standard.object(forKey: lastKey) as? Date }

    /// Schreibt höchstens einmal pro Tag (sofern `force` nicht gesetzt ist) und behält die letzten 10 Dateien.
    @discardableResult
    static func run(_ items: [Item], force: Bool = false) -> String? {
        guard let folder else { return force ? String(localized: "Kein Backup-Ordner gewählt.") : nil }
        if !force, let last = lastRun, Calendar.current.isDateInToday(last) { return nil }
        let granted = folder.startAccessingSecurityScopedResource()
        defer { if granted { folder.stopAccessingSecurityScopedResource() } }
        do {
            let name = "Regal-Backup-\(Date.now.formatted(.iso8601.year().month().day())).json"
            try Backup.exportJSON(items).write(to: folder.appendingPathComponent(name), options: .atomic)
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("Regal-Backup-") && $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            files.dropFirst(keep).forEach { try? FileManager.default.removeItem(at: $0) }
            UserDefaults.standard.set(Date.now, forKey: lastKey)
            return String(localized: "Backup gespeichert: \(name)")
        } catch {
            return String(localized: "Backup fehlgeschlagen: \(error.localizedDescription)")
        }
    }
}
