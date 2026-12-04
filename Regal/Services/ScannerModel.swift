import AVFoundation
import AppKit
import SwiftUI
import Vision

private final class OCRRequestFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var wanted = false
    func request() { lock.lock(); wanted = true; lock.unlock() }
    func take() -> Bool { lock.lock(); defer { lock.unlock() }; let w = wanted; wanted = false; return w }
}

struct ScanEvent: Equatable {
    let id = UUID()
    let code: String
}

/// Liest EAN-13/EAN-8/UPC-E (ISBN ist EAN-13) live von der Mac-Kamera
/// und kann auf Knopfdruck den Text im Bild erkennen (Titel auf dem Cover).
@MainActor
final class ScannerModel: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Status { case idle, running, denied, unavailable }

    let session = AVCaptureSession()
    @Published var status: Status = .idle
    @Published var lastCode: String?
    @Published var recognizedLines: [String]?
    @Published var lastEvent: ScanEvent?
    /// Dauerbetrieb (Serien-Scan): Die Kamera bleibt an, jeder neue Code löst ein Ereignis aus.
    var continuous = false
    private var lastContinuousCode = ""
    private var lastContinuousAt = Date.distantPast

    private var configured = false
    private var armed = true
    private let ocrFlag = OCRRequestFlag()
    private let sessionQueue = DispatchQueue(label: "regal.scanner.session")
    private let videoQueue = DispatchQueue(label: "regal.scanner.video")

    func start() async {
        lastCode = nil
        lastContinuousCode = ""
        recognizedLines = nil
        armed = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { status = .denied; return }
        default:
            status = .denied; return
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

    /// Liest den Text des nächsten Kamerabilds.
    func readText() {
        recognizedLines = nil
        ocrFlag.request()
    }

    private func configureIfNeeded() -> Bool {
        if configured { return true }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        configured = true
        return true
    }

    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                                   from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        if ocrFlag.take() {
            let lines = Self.recognizeText(in: buffer)
            Task { @MainActor in self.recognizedLines = lines }
        }

        let request = VNDetectBarcodesRequest()
        request.symbologies = [.ean13, .ean8, .upce]
        try? VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])
        guard let payload = request.results?.first?.payloadStringValue else { return }
        Task { @MainActor in self.handle(payload) }
    }

    /// Zeilen, sortiert nach Schriftgröße (große Schrift = wahrscheinlich der Titel).
    nonisolated static func recognizeText(in buffer: CVPixelBuffer) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["de-DE", "en-US"]
        try? VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])
        return (request.results ?? [])
            .compactMap { o -> (String, CGFloat)? in
                guard let c = o.topCandidates(1).first, c.confidence > 0.4, c.string.count >= 2 else { return nil }
                return (c.string, o.boundingBox.height)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    private func handle(_ code: String) {
        if continuous {
            // Derselbe Code, der im Bild bleibt, zählt nur einmal.
            let now = Date()
            let isRepeat = code == lastContinuousCode && now.timeIntervalSince(lastContinuousAt) < 3
            lastContinuousAt = now
            guard !isRepeat else { return }
            lastContinuousCode = code
            lastEvent = ScanEvent(code: code)
            NSSound(named: "Pop")?.play()
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            return
        }
        guard armed else { return }
        armed = false
        lastCode = code
        stop()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: NSView {
        override func makeBackingLayer() -> CALayer { AVCaptureVideoPreviewLayer() }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        init() { super.init(frame: .zero); wantsLayer = true }
        required init?(coder: NSCoder) { fatalError() }
    }

    func makeNSView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateNSView(_ nsView: PreviewView, context: Context) {}
}
