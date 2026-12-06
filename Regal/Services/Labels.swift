import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Etikettenbogen als PDF: Artikel-Etiketten mit QR-Code oder Strichcode und Standort-Schilder fürs Regal.
struct LabelLayout: Identifiable, Hashable {
    let id: String
    let name: String
    let columns: Int
    let rows: Int
    let width: Double    // mm
    let height: Double   // mm
    var perPage: Int { columns * rows }

    static let all: [LabelLayout] = [
        LabelLayout(id: "3x8", name: String(localized: "3 × 8 · 63,5 × 33,9 mm"), columns: 3, rows: 8, width: 63.5, height: 33.9),
        LabelLayout(id: "3x7", name: String(localized: "3 × 7 · 63,5 × 38,1 mm"), columns: 3, rows: 7, width: 63.5, height: 38.1),
        LabelLayout(id: "2x7", name: String(localized: "2 × 7 · 99,1 × 38,1 mm"), columns: 2, rows: 7, width: 99.1, height: 38.1),
        LabelLayout(id: "4x11", name: String(localized: "4 × 11 · 48,5 × 25,4 mm"), columns: 4, rows: 11, width: 48.5, height: 25.4),
    ]
}

enum CodeStyle: String, CaseIterable, Identifiable {
    case qr, barcode, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .qr: String(localized: "QR-Code")
        case .barcode: String(localized: "Strichcode (Code 128)")
        case .none: String(localized: "Ohne Code")
        }
    }
}

struct LabelEntry {
    var code: String
    var title: String
    var line2: String = ""
    var line3: String = ""
    var big: Bool = false
}

enum LabelPDF {
    private static let mm: CGFloat = 72 / 25.4
    private static let ciContext = CIContext()

    /// Ein Etikett pro Artikel. Der Code ist der Strichcode (EAN/ISBN), sonst die interne Kennung.
    static func entries(for items: [Item], creator: Bool, location: Bool) -> [LabelEntry] {
        items.map { i in
            var e = LabelEntry(code: i.barcode.isEmpty ? i.uid : i.barcode, title: i.title)
            if creator { e.line2 = [i.creator, i.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
            if location { e.line3 = i.location }
            return e
        }
    }

    /// Ein Schild pro Standort („Wohnzimmer, Regal 2“) mit Anzahl der Artikel.
    static func locationEntries(for items: [Item]) -> [LabelEntry] {
        let groups = Dictionary(grouping: items.filter { !$0.location.trimmingCharacters(in: .whitespaces).isEmpty }) {
            $0.location.trimmingCharacters(in: .whitespaces)
        }
        return groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            LabelEntry(code: "regal-ort:" + name, title: name, line2: String(localized: "\(groups[name]?.count ?? 0) Artikel"), big: true)
        }
    }

    static func pageCount(entries: Int, skip: Int, layout: LabelLayout) -> Int {
        max(1, Int((Double(entries + skip) / Double(layout.perPage)).rounded(.up)))
    }

    static func make(_ entries: [LabelEntry], layout: LabelLayout, style: CodeStyle, border: Bool, skip: Int) -> Data {
        var box = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }

        let w = CGFloat(layout.width) * mm, h = CGFloat(layout.height) * mm
        let left = (box.width - CGFloat(layout.columns) * w) / 2
        let top = (box.height - CGFloat(layout.rows) * h) / 2
        let slots: [LabelEntry?] = Array(repeating: nil, count: min(max(skip, 0), layout.perPage - 1)) + entries.map { Optional($0) }

        for start in stride(from: 0, to: max(slots.count, 1), by: layout.perPage) {
            ctx.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            for i in 0..<layout.perPage where start + i < slots.count {
                let col = i % layout.columns, row = i / layout.columns
                let rect = CGRect(x: left + CGFloat(col) * w, y: box.height - top - CGFloat(row + 1) * h, width: w, height: h)
                if border {
                    ctx.setStrokeColor(NSColor(white: 0.75, alpha: 1).cgColor)
                    ctx.setLineWidth(0.4)
                    ctx.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
                }
                guard let entry = slots[start + i] else { continue }
                draw(entry, in: rect, style: style, ctx: ctx)
            }
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    private static func draw(_ e: LabelEntry, in rect: CGRect, style: CodeStyle, ctx: CGContext) {
        let pad = 2.8 * mm
        let inner = rect.insetBy(dx: pad, dy: pad * 0.8)
        var textRect = inner
        let barcodeMode = style == .barcode && !e.code.isEmpty && e.code.allSatisfy(\.isASCII) && e.code.count <= 20

        if style != .none, !e.code.isEmpty {
            if barcodeMode, let image = codeImage(e.code, barcode: true) {
                let bh = inner.height * 0.38
                ctx.interpolationQuality = .none
                ctx.draw(image, in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: bh))
                textRect = CGRect(x: inner.minX, y: inner.minY + bh + 3, width: inner.width, height: inner.height - bh - 3)
            } else if let image = codeImage(e.code, barcode: false) {
                let side = min(inner.height, inner.width * 0.42)
                ctx.interpolationQuality = .none
                ctx.draw(image, in: CGRect(x: inner.minX, y: inner.midY - side / 2, width: side, height: side))
                textRect = CGRect(x: inner.minX + side + 6, y: inner.minY, width: inner.width - side - 6, height: inner.height)
            }
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let text = NSMutableAttributedString()
        let titleFont = NSFont.boldSystemFont(ofSize: e.big ? 15 : 8.5)
        text.append(NSAttributedString(string: e.title, attributes: [.font: titleFont, .foregroundColor: NSColor.black, .paragraphStyle: paragraph]))
        for extra in [e.line2, e.line3] where !extra.isEmpty {
            text.append(NSAttributedString(string: "\n" + extra,
                                           attributes: [.font: NSFont.systemFont(ofSize: e.big ? 10 : 7.5), .foregroundColor: NSColor.darkGray, .paragraphStyle: paragraph]))
        }
        text.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private static func codeImage(_ payload: String, barcode: Bool) -> CGImage? {
        let output: CIImage?
        if barcode {
            let f = CIFilter.code128BarcodeGenerator()
            f.message = Data(payload.utf8)
            f.quietSpace = 0
            output = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 3, y: 30))
        } else {
            let f = CIFilter.qrCodeGenerator()
            f.message = Data(payload.utf8)
            f.correctionLevel = "M"
            output = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        }
        guard let output else { return nil }
        return ciContext.createCGImage(output, from: output.extent)
    }
}
