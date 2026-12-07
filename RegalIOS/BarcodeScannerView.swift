import SwiftUI
import VisionKit

/// Liest EAN/ISBN-Strichcodes mit der Kamera.
struct BarcodeScannerView: UIViewControllerRepresentable {
    var continuous = false
    var onCode: (String) -> Void

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .accurate, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(continuous: continuous, onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        let continuous: Bool
        private var done = false
        init(continuous: Bool, onCode: @escaping (String) -> Void) { self.continuous = continuous; self.onCode = onCode }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard continuous || !done else { return }
            for case .barcode(let b) in items {
                if let s = b.payloadStringValue {
                    done = !continuous
                    onCode(s)
                    if !continuous { return }
                }
            }
        }
    }
}
