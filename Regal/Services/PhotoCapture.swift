import AVFoundation
import CoreImage
import Vision
import SwiftUI

/// Ergebnis einer Aufnahme: ausgeschnittenes, geradegezogenes Bild plus erkannte Textzeilen.
struct PhotoResult {
    let image: CGImage
    /// Textzeilen, größte Schrift zuerst.
    let lines: [String]
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var v = false
    init(_ v: Bool = false) { self.v = v }
    var value: Bool { get { lock.lock(); defer { lock.unlock() }; return v } set { lock.lock(); v = newValue; lock.unlock() } }
    func take() -> Bool { lock.lock(); defer { lock.unlock() }; let r = v; v = false; return r }
}

/// Nur auf der Video-Queue benutzt.
private final class Tracker: @unchecked Sendable {
    var last: [CGPoint]?
    var stable = 0
    var lastRun = Date.distantPast
    var lastObservation: VNRectangleObservation?
    var lastBuffer: CVPixelBuffer?
}

/// Kamera, die ein Buch/Cover im Bild findet, ruhig gehaltene Bücher automatisch aufnimmt,
/// das Bild an den Kanten beschneidet (Perspektive entzerrt) und den Text darauf liest.
@MainActor
final class PhotoCaptureModel: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Status { case idle, running, denied, unavailable }

    let session = AVCaptureSession()
    @Published var status: Status = .idle
    /// Erkanntes Viereck in normierten Bildkoordinaten (Ursprung unten links).
    @Published var quad: [CGPoint]?
    @Published var progress: Double = 0
    @Published var frameAspect: CGFloat = 16.0 / 9.0
    @Published var result: PhotoResult?
    @Published var devices: [AVCaptureDevice] = []
    @Published var activeDeviceID = ""

    private var configured = false
    private let queue = DispatchQueue(label: "regal.photo.video")
    private let sessionQueue = DispatchQueue(label: "regal.photo.session")
    private let active = Flag(true)
    private let manual = Flag()
    private let tracker = Tracker()
    private static let needed = 7        // Bilder in Folge (≈ 1 s) bis zur automatischen Aufnahme
    private static let ciContext = CIContext()

    func refreshDevices() {
        devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
    }

    func selectCamera(_ id: String) {
        UserDefaults.standard.set(id, forKey: "scannerCameraID")
        activeDeviceID = id
        guard configured, let d = devices.first(where: { $0.uniqueID == id }),
              let input = try? AVCaptureDeviceInput(device: d) else { return }
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
    }

    func start() async {
        result = nil; quad = nil; progress = 0
        active.value = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { status = .denied; return }
        default: status = .denied; return
        }
        guard configureIfNeeded() else { status = .unavailable; return }
        let s = session
        sessionQueue.async { if !s.isRunning { s.startRunning() } }
        status = .running
    }

    func stop() {
        let s = session
        sessionQueue.async { if s.isRunning { s.stopRunning() } }
        if status == .running { status = .idle }
    }

    /// Nach „Verwerfen“ oder „Hinzufügen & weiter“: wieder nach dem nächsten Buch suchen.
    func rearm() {
        result = nil; quad = nil; progress = 0
        queue.async { [tracker] in tracker.stable = 0; tracker.last = nil }
        active.value = true
    }

    /// Sofort auslösen (falls die Automatik das Buch nicht findet).
    func captureNow() { manual.value = true }

    private func configureIfNeeded() -> Bool {
        if configured { return true }
        refreshDevices()
        let saved = UserDefaults.standard.string(forKey: "scannerCameraID") ?? ""
        guard let device = devices.first(where: { $0.uniqueID == saved }) ?? AVCaptureDevice.userPreferredCamera
                ?? AVCaptureDevice.default(for: .video) ?? devices.first,
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        activeDeviceID = device.uniqueID
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            device.unlockForConfiguration()
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .high
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        configured = true
        return true
    }

    // MARK: Bildverarbeitung (Video-Queue)

    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                                   from connection: AVCaptureConnection) {
        guard active.value, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let now = Date()
        guard now.timeIntervalSince(tracker.lastRun) > 0.13 else { return }
        tracker.lastRun = now
        tracker.lastBuffer = buffer

        let w = CGFloat(CVPixelBufferGetWidth(buffer)), h = CGFloat(CVPixelBufferGetHeight(buffer))
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.4
        request.maximumAspectRatio = 1.0
        request.minimumSize = 0.2
        request.minimumConfidence = 0.5
        request.quadratureTolerance = 25
        request.maximumObservations = 1
        try? VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])

        let obs = request.results?.first
        var points: [CGPoint]?
        if let o = obs { points = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft] }

        // Ruhig gehalten?
        if let p = points, let last = tracker.last, last.count == 4 {
            let shift = zip(p, last).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 1
            tracker.stable = shift < 0.02 ? tracker.stable + 1 : 0
        } else {
            tracker.stable = 0
        }
        tracker.last = points
        tracker.lastObservation = obs

        let wantsManual = manual.take()
        let ready = tracker.stable >= Self.needed
        let shownProgress = min(1, Double(tracker.stable) / Double(Self.needed))
        Task { @MainActor in
            self.frameAspect = w / h
            self.quad = points
            self.progress = shownProgress
        }
        guard ready || wantsManual else { return }

        active.value = false
        let corners = obs.map { ($0.topLeft, $0.topRight, $0.bottomRight, $0.bottomLeft) }
        let produced = Self.cut(buffer, corners: corners)
        tracker.stable = 0
        Task { @MainActor in
            if let produced {
                self.result = produced
                NSSound(named: "Pop")?.play()
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            } else { self.active.value = true }
        }
    }

    /// Schneidet das Viereck aus, entzerrt es, dreht es hochkant und liest den Text.
    nonisolated static func cut(_ buffer: CVPixelBuffer,
                                corners: (CGPoint, CGPoint, CGPoint, CGPoint)?) -> PhotoResult? {
        let image = CIImage(cvPixelBuffer: buffer)
        let w = image.extent.width, h = image.extent.height
        var cropped: CIImage
        if let c = corners {
            func px(_ p: CGPoint) -> CIVector { CIVector(x: p.x * w, y: p.y * h) }
            let f = CIFilter(name: "CIPerspectiveCorrection")!
            f.setValue(image, forKey: kCIInputImageKey)
            f.setValue(px(c.0), forKey: "inputTopLeft")
            f.setValue(px(c.1), forKey: "inputTopRight")
            f.setValue(px(c.2), forKey: "inputBottomRight")
            f.setValue(px(c.3), forKey: "inputBottomLeft")
            guard let out = f.outputImage else { return nil }
            cropped = out
        } else {
            // Kein Rechteck gefunden: mittlerer, hochkanter Ausschnitt.
            let side = h * 0.9
            cropped = image.cropped(to: CGRect(x: (w - side * 0.72) / 2, y: h * 0.05, width: side * 0.72, height: side))
        }
        guard let base = ciContext.createCGImage(cropped, from: cropped.extent) else { return nil }

        // Bücher stehen hochkant: bei Querformat die Richtung wählen, in der mehr Text lesbar ist.
        var best = (cg: base, lines: recognize(base))
        if base.width > Int(Double(base.height) * 1.1) {
            for turn in [CGImagePropertyOrientation.right, .left] {
                let rotated = ciContext.createCGImage(CIImage(cgImage: base).oriented(turn),
                                                      from: CIImage(cgImage: base).oriented(turn).extent)
                if let r = rotated {
                    let l = recognize(r)
                    if l.joined().count > best.lines.joined().count { best = (r, l) }
                }
            }
        }
        return PhotoResult(image: best.cg, lines: best.lines)
    }

    /// Textzeilen, größte Schrift zuerst.
    nonisolated static func recognize(_ image: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["de-DE", "en-US"]
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? [])
            .compactMap { o -> (String, CGFloat)? in
                guard let c = o.topCandidates(1).first, c.confidence > 0.4, c.string.count >= 2 else { return nil }
                return (c.string, o.boundingBox.height)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}

/// Kamerabild ohne Spiegelung, damit das erkannte Viereck exakt darüber liegt.
struct PhotoPreview: NSViewRepresentable {
    let session: AVCaptureSession

    final class V: NSView {
        override func makeBackingLayer() -> CALayer { AVCaptureVideoPreviewLayer() }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        init() { super.init(frame: .zero); wantsLayer = true }
        required init?(coder: NSCoder) { fatalError() }
    }

    func makeNSView(context: Context) -> V {
        let v = V()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspect
        if let c = v.preview.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = false
        }
        return v
    }
    func updateNSView(_ v: V, context: Context) {
        if let c = v.preview.connection, c.isVideoMirroringSupported, c.isVideoMirrored {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = false
        }
    }
}
