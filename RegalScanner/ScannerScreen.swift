import SwiftUI
import VisionKit

struct ScannerScreen: View {
    @EnvironmentObject private var link: MacLink
    @AppStorage("pairCode") private var pairCode = ""

    var body: some View {
        VStack(spacing: 0) {
            if link.connected {
                BarcodeScanner { link.send($0) }
                    .ignoresSafeArea(edges: .top)
                Text(link.feedback.isEmpty ? String(localized: "Strichcode vor die Kamera halten") : link.feedback)
                    .font(.headline).padding()
                Button("Trennen") { link.disconnect() }.padding(.bottom)
            } else {
                Form {
                    Section {
                        TextField("Kopplungscode vom Mac", text: $pairCode)
                            .keyboardType(.numberPad)
                        Button("Verbinden") { link.connect(pairCode: pairCode) }
                            .disabled(pairCode.count != 6)
                    } header: {
                        Text("Regal Scanner")
                    } footer: {
                        Text("Am Mac: Regal › Einstellungen › iPhone-Scanner einschalten. Dort steht der sechsstellige Code. Beide Geräte müssen im selben WLAN sein.")
                    }
                    Text(link.status).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct BarcodeScanner: UIViewControllerRepresentable {
    var onCode: (String) -> Void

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
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let b) in items { if let s = b.payloadStringValue { onCode(s) } }
        }
    }
}
