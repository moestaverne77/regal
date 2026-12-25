import AVFoundation
import SwiftUI

/// Kameraansicht zum Fotografieren einer Sammelkarte. Die Texterkennung läuft erst nach dem Foto (siehe `CardOCRReader`),
/// auf dem Gerät: Das Bild verlässt das Gerät nicht, nur Suchbegriffe gehen an Scryfall/TCGdex.
///
/// Karten sind klein: Formatfüllend liegt die Karte näher an der Kamera, als das Weitwinkelobjektiv scharf stellen kann.
/// Mit `closeUp` übernimmt deshalb das Ultraweitwinkel (Makro), wo es scharf stellen kann; sonst wird so weit gezoomt,
/// dass die Karte schon aus scharfem Abstand das Bild füllt.
struct CardScannerView: UIViewRepresentable {
    var handle: Handle
    var closeUp = false

    static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }

    /// Besitzt die Kamera-Sitzung und nimmt auf Knopfdruck ein Foto in voller Auflösung auf.
    @MainActor final class Handle: NSObject, AVCapturePhotoCaptureDelegate {
        let session = AVCaptureSession()
        private let output = AVCapturePhotoOutput()
        private var continuation: CheckedContinuation<UIImage?, Never>?
        private var configured = false
        private var device: AVCaptureDevice?
        /// Zoomfaktor, der dem gewohnten „1×“ entspricht (bei Kameras mit Ultraweitwinkel ist das 2).
        private var baseZoom: CGFloat = 1

        func start(closeUp: Bool = false) {
            if !configured {
                configured = true
                session.beginConfiguration()
                session.sessionPreset = .photo
                if let camera = Self.camera(closeUp: closeUp),
                   let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) {
                    session.addInput(input)
                    device = camera
                }
                if session.canAddOutput(output) { session.addOutput(output) }
                session.commitConfiguration()
                prepareDevice(closeUp: closeUp)
            }
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { if !s.isRunning { s.startRunning() } }
        }

        private static func camera(closeUp: Bool) -> AVCaptureDevice? {
            // Makro lohnt nur, wenn das Ultraweitwinkel selbst scharf stellen kann.
            if closeUp, let ultra = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back),
               ultra.isFocusModeSupported(.continuousAutoFocus) {
                for type in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualWideCamera] {
                    // Diese Kameras wechseln in der Nähe von selbst auf das Ultraweitwinkel.
                    if let d = AVCaptureDevice.default(type, for: .video, position: .back) { return d }
                }
            }
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }

        private func prepareDevice(closeUp: Bool) {
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            device.isSubjectAreaChangeMonitoringEnabled = false
            var zoom: CGFloat = 1
            if device.isVirtualDevice {
                baseZoom = device.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat($0.doubleValue) } ?? 1
                zoom = baseZoom
            } else if closeUp {
                if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
                // Abstand, aus dem eine 88 mm hohe Karte rund 70 % der langen Bildseite füllt.
                let halfAngle = Double(device.activeFormat.videoFieldOfView) / 2 * .pi / 180
                let nearest = Double(device.minimumFocusDistance)
                if halfAngle > 0, nearest > 0 {
                    let distance = (88 / 0.7 / 2) / tan(halfAngle)
                    zoom = CGFloat(min(3, max(1, nearest / distance)))
                }
            }
            device.videoZoomFactor = min(max(zoom, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
        }

        /// Stellt auf die angetippte Stelle scharf (Kamerakoordinaten 0…1).
        func focus(at point: CGPoint) {
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = point
                device.exposureMode = .continuousAutoExposure
            }
        }

        /// Zoomt um `scale` weiter, zwischen 1× und 5×.
        func zoom(by scale: CGFloat) {
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            let low = max(baseZoom, device.minAvailableVideoZoomFactor)
            let high = max(low, min(baseZoom * 5, device.maxAvailableVideoZoomFactor))
            device.videoZoomFactor = min(max(device.videoZoomFactor * scale, low), high)
        }

        /// Wartet kurz, bis die Kamera scharf gestellt hat (höchstens gut eine Sekunde).
        private func waitForFocus() async {
            guard let device else { return }
            for _ in 0..<24 where device.isAdjustingFocus { try? await Task.sleep(for: .milliseconds(50)) }
        }

        func stop() {
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { if s.isRunning { s.stopRunning() } }
        }

        /// `nil`, wenn die Kamera nicht läuft oder das Foto fehlschlägt.
        func takePhoto() async -> UIImage? {
            guard session.isRunning, continuation == nil else { return nil }
            await waitForFocus()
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
        weak var handle: Handle?

        /// Antippen stellt scharf, mit zwei Fingern wird gezoomt.
        func addGestures() {
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
            addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        }

        @objc private func tapped(_ g: UITapGestureRecognizer) {
            let p = g.location(in: self)
            handle?.focus(at: previewLayer.captureDevicePointConverted(fromLayerPoint: p))
            showFocusMark(at: p)
        }

        @objc private func pinched(_ g: UIPinchGestureRecognizer) {
            handle?.zoom(by: g.scale)
            g.scale = 1
        }

        private func showFocusMark(at p: CGPoint) {
            let mark = UIView(frame: CGRect(x: p.x - 36, y: p.y - 36, width: 72, height: 72))
            mark.layer.borderColor = UIColor.systemYellow.cgColor
            mark.layer.borderWidth = 1.5
            mark.layer.cornerRadius = 8
            mark.isUserInteractionEnabled = false
            addSubview(mark)
            UIView.animate(withDuration: 0.3, delay: 0.7) { mark.alpha = 0 } completion: { _ in mark.removeFromSuperview() }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = handle.session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.handle = handle
        v.addGestures()
        handle.start(closeUp: closeUp)
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {}

    static func dismantleUIView(_ v: PreviewView, coordinator: ()) {
        v.previewLayer.session = nil
    }
}
