import AVFoundation
import SwiftUI

/// Kameraansicht zum Fotografieren einer Sammelkarte. Die Texterkennung läuft erst nach dem Foto (siehe `CardOCRReader`),
/// auf dem Gerät: Das Bild verlässt das Gerät nicht, nur Suchbegriffe gehen an Scryfall/TCGdex.
struct CardScannerView: UIViewRepresentable {
    var handle: Handle

    static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }

    /// Besitzt die Kamera-Sitzung und nimmt auf Knopfdruck ein Foto in voller Auflösung auf.
    @MainActor final class Handle: NSObject, AVCapturePhotoCaptureDelegate {
        let session = AVCaptureSession()
        private let output = AVCapturePhotoOutput()
        private var continuation: CheckedContinuation<UIImage?, Never>?
        private var configured = false

        func start() {
            if !configured {
                configured = true
                session.beginConfiguration()
                session.sessionPreset = .photo
                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                    session.addInput(input)
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        try? device.lockForConfiguration()
                        device.focusMode = .continuousAutoFocus
                        device.unlockForConfiguration()
                    }
                }
                if session.canAddOutput(output) { session.addOutput(output) }
                session.commitConfiguration()
            }
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { if !s.isRunning { s.startRunning() } }
        }

        func stop() {
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { if s.isRunning { s.stopRunning() } }
        }

        /// `nil`, wenn die Kamera nicht läuft oder das Foto fehlschlägt.
        func takePhoto() async -> UIImage? {
            guard session.isRunning, continuation == nil else { return nil }
            return await withCheckedContinuation { c in
                continuation = c
                if let conn = output.connection(with: .video), conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
                output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
            }
        }

        nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
            let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
            Task { @MainActor in
                self.continuation?.resume(returning: image)
                self.continuation = nil
            }
        }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = handle.session
        v.previewLayer.videoGravity = .resizeAspectFill
        handle.start()
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {}

    static func dismantleUIView(_ v: PreviewView, coordinator: ()) {
        v.previewLayer.session = nil
    }
}
