import SwiftUI
import VisionKit

/// Kameraansicht zum Fotografieren einer Sammelkarte. Die Texterkennung läuft erst nach dem Foto (siehe `CardOCRReader`),
/// auf dem Gerät: Das Bild verlässt das Gerät nicht, nur Suchbegriffe gehen an Scryfall/TCGdex.
struct CardScannerView: UIViewControllerRepresentable {
    var handle: Handle

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    /// Verbindet die Kamera mit dem Auslöser-Knopf.
    @MainActor final class Handle {
        fileprivate weak var scanner: DataScannerViewController?
        /// Nimmt ein Foto in voller Auflösung auf.
        func takePhoto() async -> UIImage? { try? await scanner?.capturePhoto() }
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        // Der Scanner liefert hier nur das Kamerabild; erkannt wird erst auf dem fertigen Foto.
        let vc = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .accurate, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: false)
        handle.scanner = vc
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) { handle.scanner = vc }
}
