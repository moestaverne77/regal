import SwiftUI
import VisionKit

/// Liest den Namen einer Sammelkarte (Magic, Pokémon …) per Texterkennung auf dem Gerät.
/// Das Kamerabild verlässt das Gerät nicht; nur der erkannte Name geht als Suchbegriff an Scryfall/TCGdex.
struct CardScannerView: UIViewControllerRepresentable {
    /// Name der Karte und – falls erkannt – die Sammlernummer (z. B. „025/165“).
    var onRead: (_ name: String, _ number: String?) -> Void
    var handle: Handle

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    /// Wird vom Auslöser-Knopf benutzt, um den aktuellen Bildinhalt auszuwerten.
    final class Handle {
        fileprivate weak var scanner: DataScannerViewController?
        fileprivate var items: [RecognizedItem] = []
        var onRead: ((String, String?) -> Void)?
        /// Gibt `false` zurück, wenn kein Kartenname erkannt wurde.
        @MainActor func capture() -> Bool {
            guard scanner != nil else { return false }
            var lines: [(text: String, box: CGRect)] = []
            for case .text(let t) in items {
                let b = t.bounds
                let ys = [b.topLeft.y, b.topRight.y, b.bottomLeft.y, b.bottomRight.y]
                let xs = [b.topLeft.x, b.topRight.x, b.bottomLeft.x, b.bottomRight.x]
                lines.append((t.transcript, CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                                                   width: (xs.max() ?? 0) - (xs.min() ?? 0),
                                                   height: (ys.max() ?? 0) - (ys.min() ?? 0))))
            }
            guard let r = CardTextParser.parse(lines) else { return false }
            onRead?(r.name, r.number)
            return true
        }
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .accurate, recognizesMultipleItems: true, isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true)
        handle.scanner = vc
        handle.onRead = onRead
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        handle.scanner = vc
        handle.onRead = onRead
    }

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    /// Merkt sich laufend die erkannten Textzeilen.
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let handle: Handle
        init(handle: Handle) { self.handle = handle }
        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) { handle.items = allItems }
        func dataScanner(_ s: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) { handle.items = allItems }
        func dataScanner(_ s: DataScannerViewController, didRemove removed: [RecognizedItem], allItems: [RecognizedItem]) { handle.items = allItems }
    }
}

/// Wählt aus den erkannten Textzeilen den Kartennamen und die Sammlernummer.
enum CardTextParser {
    static func parse(_ lines: [(text: String, box: CGRect)]) -> (name: String, number: String?)? {
        // Sammlernummer: „025/165“, „123/280“ oder „TG12/TG30“.
        var number: String?
        if let re = try? NSRegularExpression(pattern: #"\b([A-Z]{0,3}\d{1,3})\s*/\s*([A-Z]{0,3}\d{2,3})\b"#) {
            for l in lines {
                let s = l.text
                if let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) {
                    number = String(s[r]).replacingOccurrences(of: " ", with: "")
                    break
                }
            }
        }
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
        let name = best.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (name, number)
    }

    private static let noise: Set<String> = ["basic", "basis", "stage 1", "stage 2", "phase 1", "phase 2",
                                             "trainer", "item", "supporter", "ability", "illus.", "pokémon"]
}
