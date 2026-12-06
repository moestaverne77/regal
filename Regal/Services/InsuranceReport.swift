import AppKit
import Foundation

/// Inventarverzeichnis als PDF für die Hausratversicherung: Übersicht je Typ, danach jeder Artikel mit Foto,
/// Kaufpreis, Zustand, Standort und geschätztem Wert.
enum InsuranceReport {
    struct Options {
        var holder = ""
        var address = ""
        var withPhotos = true
        var minValue = 0.0
        var byValue = false
    }

    static func selection(_ items: [Item], _ o: Options) -> [Item] {
        let owned = items.filter { $0.isOwned && ($0.valueMedian ?? $0.purchasePrice ?? 0) >= o.minValue }
        if o.byValue { return owned.sorted { ($0.valueMedian ?? 0) > ($1.valueMedian ?? 0) } }
        return owned.sorted {
            if $0.kind != $1.kind { return MediaKind.allCases.firstIndex(of: $0.kind)! < MediaKind.allCases.firstIndex(of: $1.kind)! }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    private static let rowHeight: CGFloat = 68
    private static let rowsPerPage = 10

    static func pageCount(items: Int) -> Int {
        let pages = max(1, Int((Double(items) / Double(rowsPerPage)).rounded(.up)))
        let last = items - (pages - 1) * rowsPerPage
        return 1 + pages + (last >= rowsPerPage ? 1 : 0)
    }

    static func pdf(_ items: [Item], options o: Options) -> Data {
        let list = selection(items, o)
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }

        let margin: CGFloat = 40
        let totalPages = pageCount(items: list.count)
        var pageNumber = 0

        func euro(_ v: Double?) -> String { v.map { $0.formatted(.currency(code: "EUR")) } ?? "–" }
        func day(_ d: Date?) -> String { d?.formatted(date: .numeric, time: .omitted) ?? "–" }

        func text(_ s: String, _ rect: CGRect, size: CGFloat = 9, bold: Bool = false, color: NSColor = .black, align: NSTextAlignment = .left) {
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = .byTruncatingTail
            p.alignment = align
            NSAttributedString(string: s, attributes: [
                .font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size),
                .foregroundColor: color, .paragraphStyle: p,
            ]).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        func begin() {
            pageNumber += 1
            ctx.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        }
        func end() {
            text(String(localized: "Regal · Inventarverzeichnis\(o.holder.isEmpty ? "" : " · \(o.holder)")"), CGRect(x: margin, y: 22, width: 360, height: 12),
                 size: 8, color: .gray)
            text(String(localized: "Seite \(pageNumber) von \(totalPages)"), CGRect(x: box.width - margin - 120, y: 22, width: 120, height: 12),
                 size: 8, color: .gray, align: .right)
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }
        func rule(y: CGFloat, gray: CGFloat = 0.8) {
            ctx.setStrokeColor(NSColor(white: gray, alpha: 1).cgColor)
            ctx.setLineWidth(0.5)
            ctx.move(to: CGPoint(x: margin, y: y))
            ctx.addLine(to: CGPoint(x: box.width - margin, y: y))
            ctx.strokePath()
        }

        // MARK: Deckblatt
        begin()
        var y = box.height - margin - 20
        text(String(localized: "Inventarverzeichnis"), CGRect(x: margin, y: y - 10, width: 400, height: 30), size: 24, bold: true)
        y -= 30
        text(String(localized: "Bücher, Tonträger, Filme, Spiele und weitere Sammlungsstücke"), CGRect(x: margin, y: y - 6, width: 480, height: 16),
             size: 11, color: .darkGray)
        y -= 44
        let info: [(String, String)] = [
            (String(localized: "Eigentümer"), o.holder.isEmpty ? "–" : o.holder),
            (String(localized: "Anschrift"), o.address.isEmpty ? "–" : o.address),
            (String(localized: "Stand"), Date.now.formatted(date: .long, time: .omitted)),
            (String(localized: "Erfasste Artikel"), String(list.count)),
        ]
        for (label, value) in info {
            text(label, CGRect(x: margin, y: y, width: 110, height: 14), size: 10, color: .darkGray)
            text(value, CGRect(x: margin + 120, y: y, width: 380, height: 14), size: 10, bold: true)
            y -= 20
        }
        y -= 20
        text(String(localized: "Typ"), CGRect(x: margin, y: y, width: 160, height: 14), size: 9, bold: true)
        text(String(localized: "Anzahl"), CGRect(x: margin + 170, y: y, width: 60, height: 14), size: 9, bold: true, align: .right)
        text(String(localized: "Kaufpreise"), CGRect(x: margin + 260, y: y, width: 110, height: 14), size: 9, bold: true, align: .right)
        text(String(localized: "Geschätzter Wert"), CGRect(x: margin + 390, y: y, width: 125, height: 14), size: 9, bold: true, align: .right)
        y -= 6
        rule(y: y, gray: 0.5)
        y -= 18
        for kind in MediaKind.allCases {
            let group = list.filter { $0.kind == kind }
            guard !group.isEmpty else { continue }
            text(kind.title, CGRect(x: margin, y: y, width: 160, height: 14), size: 10)
            text(String(group.count), CGRect(x: margin + 170, y: y, width: 60, height: 14), size: 10, align: .right)
            text(euro(group.compactMap(\.purchasePrice).reduce(0, +)), CGRect(x: margin + 260, y: y, width: 110, height: 14), size: 10, align: .right)
            text(euro(group.compactMap(\.valueMedian).reduce(0, +)), CGRect(x: margin + 390, y: y, width: 125, height: 14), size: 10, align: .right)
            y -= 18
        }
        rule(y: y + 12, gray: 0.5)
        y -= 4
        text(String(localized: "Gesamt"), CGRect(x: margin, y: y, width: 160, height: 14), size: 10, bold: true)
        text(String(list.count), CGRect(x: margin + 170, y: y, width: 60, height: 14), size: 10, bold: true, align: .right)
        text(euro(list.compactMap(\.purchasePrice).reduce(0, +)), CGRect(x: margin + 260, y: y, width: 110, height: 14), size: 10, bold: true, align: .right)
        text(euro(list.compactMap(\.valueMedian).reduce(0, +)), CGRect(x: margin + 390, y: y, width: 125, height: 14), size: 10, bold: true, align: .right)
        y -= 50
        let note = String(localized: """
        Hinweise: Die Kaufpreise sind die in Regal eingetragenen Anschaffungspreise; Artikel ohne Kaufpreis fehlen in dieser Summe. \
        Der geschätzte Wert ist ein Marktpreis aus aktuellen Angeboten (eBay, Discogs) zum jeweils genannten Stand. \
        Er ist kein Gutachten und kein Verkaufspreis. Zu den Artikeln gehören, soweit vorhanden, Titel, Strichcode, \
        Zustand, Standort und ein Foto des Covers. Bewahre zusätzlich Kaufbelege auf.
        """)
        text(note, CGRect(x: margin, y: y - 60, width: box.width - margin * 2, height: 70), size: 9, color: .darkGray)
        end()

        // MARK: Artikel
        func signature(at signY: CGFloat) {
            rule(y: signY, gray: 0.3)
            text(String(localized: "Ort, Datum"), CGRect(x: margin, y: signY - 14, width: 200, height: 12), size: 8.5, color: .darkGray)
            ctx.move(to: CGPoint(x: margin + 280, y: signY))
            ctx.addLine(to: CGPoint(x: box.width - margin, y: signY))
            ctx.strokePath()
            text(String(localized: "Unterschrift"), CGRect(x: margin + 280, y: signY - 14, width: 200, height: 12), size: 8.5, color: .darkGray)
        }
        var signed = false
        var index = 0
        while index < list.count || pageNumber == 1 {
            begin()
            var top = box.height - margin
            text(String(localized: "Artikel"), CGRect(x: margin, y: top - 14, width: 200, height: 16), size: 13, bold: true)
            top -= 30
            rule(y: top + 4, gray: 0.5)
            var count = 0
            while count < rowsPerPage, index < list.count {
                let item = list[index]
                let rowTop = top - CGFloat(count) * rowHeight
                let rowBottom = rowTop - rowHeight
                var textX = margin
                if o.withPhotos {
                    if let d = item.coverData, let image = NSImage(data: d), image.size.height > 0 {
                        let maxW: CGFloat = 40, maxH: CGFloat = rowHeight - 12
                        let scale = min(maxW / image.size.width, maxH / image.size.height)
                        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                        image.draw(in: CGRect(x: margin, y: rowTop - 6 - size.height, width: size.width, height: size.height))
                    } else {
                        ctx.setStrokeColor(NSColor(white: 0.8, alpha: 1).cgColor)
                        ctx.stroke(CGRect(x: margin, y: rowTop - 6 - 52, width: 36, height: 52))
                    }
                    textX = margin + 52
                }
                let rightX = box.width - margin - 150
                let leftWidth = rightX - textX - 8
                text("\(index + 1). \(item.title)", CGRect(x: textX, y: rowTop - 18, width: leftWidth, height: 14), size: 10, bold: true)
                let sub = [item.kind.singular, item.creator, item.publisher, item.year.map(String.init) ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                text(sub, CGRect(x: textX, y: rowTop - 32, width: leftWidth, height: 12), size: 8.5, color: .darkGray)
                let details = [item.barcode.isEmpty ? "" : String(localized: "EAN/ISBN \(item.barcode)"),
                               item.condition == .unknown ? "" : item.condition.label,
                               item.location.isEmpty ? "" : String(localized: "Standort: \(item.location)")]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                text(details, CGRect(x: textX, y: rowTop - 45, width: leftWidth, height: 12), size: 8.5, color: .darkGray)
                if !item.seriesLabel.isEmpty {
                    text(String(localized: "Reihe: \(item.seriesLabel)"), CGRect(x: textX, y: rowTop - 57, width: leftWidth, height: 12), size: 8.5, color: .darkGray)
                }

                text(String(localized: "Kaufpreis"), CGRect(x: rightX, y: rowTop - 18, width: 60, height: 12), size: 8.5, color: .darkGray)
                text(euro(item.purchasePrice), CGRect(x: rightX + 55, y: rowTop - 18, width: 95, height: 12), size: 9, align: .right)
                text(String(localized: "gekauft am"), CGRect(x: rightX, y: rowTop - 31, width: 60, height: 12), size: 8.5, color: .darkGray)
                text(day(item.purchaseDate), CGRect(x: rightX + 55, y: rowTop - 31, width: 95, height: 12), size: 9, align: .right)
                text(String(localized: "Schätzwert"), CGRect(x: rightX, y: rowTop - 44, width: 60, height: 12), size: 8.5, color: .darkGray)
                text(euro(item.valueMedian), CGRect(x: rightX + 55, y: rowTop - 44, width: 95, height: 12), size: 9, bold: true, align: .right)
                if let updated = item.valueUpdatedAt {
                    text(String(localized: "Stand \(day(updated))"), CGRect(x: rightX, y: rowTop - 57, width: 150, height: 12), size: 7.5, color: .gray, align: .right)
                }
                rule(y: rowBottom + 2)
                index += 1
                count += 1
            }
            if index >= list.count, count < rowsPerPage {
                signature(at: max(top - CGFloat(count) * rowHeight - 50, 70))
                signed = true
            }
            end()
            if list.isEmpty { break }
        }

        if !signed {
            begin()
            signature(at: box.height - margin - 60)
            end()
        }
        ctx.closePDF()
        return data as Data
    }
}
