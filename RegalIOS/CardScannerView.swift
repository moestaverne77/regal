import SwiftUI
import VisionKit

/// Ergebnis einer Kartenerkennung: Name, Sammlernummer, Set-Kürzel und (wenn möglich) ein Foto der Karte.
struct CardReading {
    var name: String
    var number: String?
    var setCode: String?
    var photo: UIImage?
}

/// Liest den Namen einer Sammelkarte (Magic, Pokémon …) per Texterkennung auf dem Gerät.
/// Das Kamerabild verlässt das Gerät nicht; nur der erkannte Name geht als Suchbegriff an Scryfall/TCGdex.
struct CardScannerView: UIViewControllerRepresentable {
    var handle: Handle

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    /// Verbindet die Kamera mit der Oberfläche: Auslöser-Knopf, automatisches Erkennen und Serienmodus.
    @MainActor final class Handle {
        fileprivate weak var scanner: DataScannerViewController?
        fileprivate var items: [RecognizedItem] = []
        var onRead: ((CardReading) -> Void)?
        /// Erkennt von selbst, sobald derselbe Name mehrere Bilder lang stabil gelesen wird.
        var auto = true
        private var candidate: String?
        private var candidateCount = 0
        private var fired: String?

        fileprivate func ingest(_ all: [RecognizedItem]) {
            items = all
            guard auto else { return }
            guard let r = readNow() else { candidate = nil; candidateCount = 0; fired = nil; return }
            let key = r.name.lowercased()
            if key == candidate { candidateCount += 1 } else { candidate = key; candidateCount = 1 }
            if candidateCount >= 4, key != fired {
                fired = key
                fire(r)
            }
        }

        private func readNow() -> CardReading? {
            var lines: [(text: String, box: CGRect)] = []
            for case .text(let t) in items {
                let b = t.bounds
                let ys = [b.topLeft.y, b.topRight.y, b.bottomLeft.y, b.bottomRight.y]
                let xs = [b.topLeft.x, b.topRight.x, b.bottomLeft.x, b.bottomRight.x]
                lines.append((t.transcript, CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                                                   width: (xs.max() ?? 0) - (xs.min() ?? 0),
                                                   height: (ys.max() ?? 0) - (ys.min() ?? 0))))
            }
            guard let r = CardTextParser.parse(lines) else { return nil }
            return CardReading(name: r.name, number: r.number, setCode: r.setCode, photo: nil)
        }

        private func fire(_ r: CardReading) {
            Task { @MainActor in
                var reading = r
                reading.photo = try? await scanner?.capturePhoto()
                onRead?(reading)
            }
        }

        /// Gibt `false` zurück, wenn kein Kartenname erkannt wurde.
        func capture() -> Bool {
            guard let r = readNow() else { return false }
            fired = r.name.lowercased()
            fire(r)
            return true
        }
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .accurate, recognizesMultipleItems: true, isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true)
        handle.scanner = vc
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) { handle.scanner = vc }

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    /// Merkt sich laufend die erkannten Textzeilen.
    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let handle: Handle
        init(handle: Handle) { self.handle = handle }
        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) { handle.ingest(allItems) }
        func dataScanner(_ s: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) { handle.ingest(allItems) }
        func dataScanner(_ s: DataScannerViewController, didRemove removed: [RecognizedItem], allItems: [RecognizedItem]) { handle.ingest(allItems) }
    }
}

/// Wählt aus den erkannten Textzeilen den Kartennamen, die Sammlernummer und das Set-Kürzel.
enum CardTextParser {
    struct Result { var name: String; var number: String?; var setCode: String? }

    static func parse(_ lines: [(text: String, box: CGRect)]) -> Result? {
        func firstMatch(_ pattern: String, group: Int = 0) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
            for l in lines {
                let s = l.text
                if let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                   let r = Range(m.range(at: group), in: s) { return String(s[r]) }
            }
            return nil
        }
        // Sammlernummer: „025/165“, „123/280“ oder „TG12/TG30“.
        var number = firstMatch(#"\b([A-Z]{0,3}\d{1,3})\s*/\s*([A-Z]{0,3}\d{2,3})\b"#)?.replacingOccurrences(of: " ", with: "")
        // Magic: Nummer allein („0123“ oder „123 R“) und Set-Kürzel mit Sprache („MKM • EN“).
        if number == nil { number = firstMatch(#"^\s*(\d{2,4})\s*[RUCMLST]?\s*$"#, group: 1) }
        let setCode = firstMatch(#"\b([A-Z0-9]{3,5})\s*[•·\-]\s*(?:EN|DE|FR|IT|ES|PT|JA|KO|RU|ZH)\b"#, group: 1)?.lowercased()

        // Name: oberste Zeile mit überwiegend Buchstaben, ohne Zahlen/Kosten und nicht zu kurz.
        let candidates = lines.filter { l in
            let t = l.text.trimmingCharacters(in: .whitespaces)
            let letters = t.filter(\.isLetter).count
            return t.count >= 3 && letters * 10 >= t.count * 7 && !t.contains("/")
                && !Self.noise.contains(t.lowercased())
        }
        // Namen stehen oben auf der Karte; bei gleicher Höhe gewinnt die größere Schrift.
        guard let best = candidates.min(by: { a, b in
            let ay = a.box.minY - a.box.height * 0.5, by = b.box.minY - b.box.height * 0.5
            return ay < by
        }) else { return nil }
        return Result(name: best.text.trimmingCharacters(in: .whitespacesAndNewlines), number: number, setCode: setCode)
    }

    private static let noise: Set<String> = ["basic", "basis", "stage 1", "stage 2", "phase 1", "phase 2",
                                             "trainer", "item", "supporter", "ability", "illus.", "pokémon"]
}
