import AVFoundation
import AppKit
import SwiftUI
import Vision

/// Liest EAN-13/EAN-8/UPC-E (ISBN ist EAN-13) live von der Mac-Kamera.
@MainActor
final class ScannerModel: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Status { case idle, running, denied, unavailable }

    let session = AVCaptureSession()
    @Published var status: Status = .idle
    @Published var lastCode: String?

    private var configured = false
    private var armed = true
    private let sessionQueue = DispatchQueue(label: "regal.scanner.session")
    private let videoQueue = DispatchQueue(label: "regal.scanner.video")

    func start() async {
        lastCode = nil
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
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.ean13, .ean8, .upce]
        try? VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])
        guard let payload = request.results?.first?.payloadStringValue else { return }
        Task { @MainActor in self.handle(payload) }
    }

    private func handle(_ code: String) {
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
