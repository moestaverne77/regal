import AVFoundation
import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Nimmt auf Knopfdruck ein Foto in voller Auflösung auf – mit der Mac-Kamera oder einem iPhone („Continuity Camera“).
@MainActor
final class AlbumCameraModel: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    enum Status { case idle, running, denied, unavailable }

    let session = AVCaptureSession()
    @Published var status: Status = .idle
    @Published var devices: [AVCaptureDevice] = []
    @Published var activeDeviceID = ""

    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "regal.album.session")
    private var configured = false
    private var continuation: CheckedContinuation<Data?, Never>?

    func refreshDevices() {
        devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                                   mediaType: .video, position: .unspecified).devices
    }

    func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { status = .denied; return }
        default: status = .denied; return
        }
        guard configureIfNeeded() else { status = .unavailable; return }
        let s = session
        queue.async { if !s.isRunning { s.startRunning() } }
        status = .running
    }

    func stop() {
        let s = session
        queue.async { if s.isRunning { s.stopRunning() } }
        if status == .running { status = .idle }
    }

    func select(_ id: String) {
        UserDefaults.standard.set(id, forKey: "scannerCameraID")
        activeDeviceID = id
        guard configured, let device = devices.first(where: { $0.uniqueID == id }),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
    }

    private func configureIfNeeded() -> Bool {
        if configured { return true }
        refreshDevices()
        let saved = UserDefaults.standard.string(forKey: "scannerCameraID") ?? ""
        guard let device = devices.first(where: { $0.uniqueID == saved }) ?? AVCaptureDevice.userPreferredCamera
                ?? AVCaptureDevice.default(for: .video) ?? devices.first,
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        activeDeviceID = device.uniqueID
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        session.addOutput(output)
        configured = true
        return true
    }

    func takePhoto() async -> Data? {
        guard status == .running, session.isRunning, continuation == nil, output.connection(with: .video) != nil else { return nil }
        return await withCheckedContinuation { c in
            continuation = c
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        Task { @MainActor in
            continuation?.resume(returning: data)
            continuation = nil
        }
    }
}

/// LP oder CD per Foto erkennen: erst das Cover, bei Bedarf die Rückseite. Aufnahme mit der Kamera,
/// oder ein vorhandenes Bild wählen, hineinziehen oder einfügen. Die Texterkennung läuft auf dem Mac.
struct AlbumPhotoSheet: View {
    enum Side: Hashable { case front, back }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var startAsWishlist = false
    var startKind: MediaKind = .lp
    var onAdded: (Item) -> Void = { _ in }

    @StateObject private var camera = AlbumCameraModel()
    @State private var side: Side = .front
    @State private var kind: MediaKind = .lp
    @State private var wishlist = false
    @State private var working = false
    @State private var importing = false
    @State private var dropTarget = false
    @State private var preview: CGImage?
    @State private var results: [ItemDraft] = []
    @State private var chosen: ItemDraft.ID?
    @State private var frontLines: [AlbumRecognizer.Line] = []
    @State private var texts: [String] = []
    @State private var boldTitles: [String] = []
    @State private var message: String?
    @State private var adding = false
    private let lookup = LookupService()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Seite", selection: $side) {
                    Text("Cover").tag(Side.front)
                    Text("Rückseite").tag(Side.back)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Picker("Typ", selection: $kind) {
                    Text(MediaKind.lp.singular).tag(MediaKind.lp)
                    Text(MediaKind.cd.singular).tag(MediaKind.cd)
                }
                .labelsHidden().frame(width: 90)
                Spacer()
                if camera.devices.count > 1 {
                    Picker("Kamera", selection: Binding(get: { camera.activeDeviceID }, set: { camera.select($0) })) {
                        ForEach(camera.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                    }.frame(width: 240)
                }
            }
            .padding()
            Divider()
            HStack(alignment: .top, spacing: 14) {
                source.frame(width: 360)
                list.frame(maxWidth: .infinity)
            }
            .padding()
            .frame(maxHeight: .infinity)
            Divider()
            HStack {
                Button("Fertig") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Toggle("Wunschliste", isOn: $wishlist).toggleStyle(.checkbox)
                Button("Zum Regal hinzufügen") { Task { await add() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen == nil || adding || working)
            }
            .padding()
        }
        .frame(width: 800, height: 580)
        .task { wishlist = startAsWishlist; kind = startKind; await camera.start() }
        .onDisappear { camera.stop() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { open(url) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            open(url)
            return true
        } isTargeted: { dropTarget = $0 }
    }

    // MARK: Aufnahme

    private var source: some View {
        VStack(spacing: 10) {
            ZStack {
                Color.black
                switch camera.status {
                case .denied:
                    Text("Kein Zugriff auf die Kamera. Erlaube ihn unter Systemeinstellungen › Datenschutz › Kamera.")
                        .foregroundStyle(.white).multilineTextAlignment(.center).padding()
                case .unavailable:
                    Text("Keine Kamera gefunden.").foregroundStyle(.white)
                default:
                    PhotoPreview(session: camera.session)
                }
                if working { ProgressView().controlSize(.large).padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: dropTarget ? 3 : 0))
            HStack {
                Button("Foto aufnehmen", systemImage: "camera.shutter.button") { Task { await shoot() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(working || camera.status != .running)
                Button("Bild wählen …", systemImage: "photo") { importing = true }.disabled(working)
                Button("Einfügen", systemImage: "doc.on.clipboard") {
                    if let data = ImageTools.clipboardPNG() { Task { await analyse(data) } }
                    else { message = String(localized: "In der Zwischenablage ist kein Bild.") }
                }
                .disabled(working)
            }
            Text(side == .front ? "Das ganze Cover ins Bild halten. Die Katalognummer sollte lesbar sein. Du kannst auch eine Bilddatei hineinziehen."
                 : "Die Rückseite ins Bild halten, sodass die Titel und die Katalognummer lesbar sind. Am schärfsten wird es mit dem iPhone als Kamera.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let preview {
                Image(decorative: preview, scale: 1).resizable().scaledToFit()
                    .frame(maxHeight: 90).clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
    }

    // MARK: Treffer

    private var list: some View {
        List(selection: $chosen) {
            if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
            ForEach(results) { d in
                HStack(spacing: 10) {
                    AsyncImage(url: d.coverURL) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Rectangle().fill(.quaternary).overlay { Image(systemName: d.kind.symbol).foregroundStyle(.secondary) } }
                    }
                    .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.title).lineLimit(2)
                        Text([d.creator, d.year.map(String.init) ?? "", d.publisher].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        Text(d.source).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .tag(d.id)
            }
            if !boldTitles.isEmpty {
                Section("Als Titel gelesen (fett)") {
                    Text(boldTitles.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if !texts.isEmpty {
                Section("Erkannter Text") {
                    Text(texts.prefix(14).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }
        .listStyle(.inset)
    }

    // MARK: Aktionen

    private func shoot() async {
        guard let data = await camera.takePhoto() else {
            message = String(localized: "Das Foto konnte nicht aufgenommen werden.")
            return
        }
        await analyse(data)
    }

    private func open(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            message = String(localized: "Das Bild konnte nicht gelesen werden.")
            return
        }
        Task { await analyse(data) }
    }

    private func analyse(_ data: Data) async {
        guard !working else { return }
        guard let image = AlbumRecognizer.load(data) else {
            message = String(localized: "Das Bild konnte nicht gelesen werden.")
            return
        }
        working = true
        defer { working = false }
        message = nil
        preview = image
        let current = side
        let lines = await AlbumRecognizer.lines(image)
        texts = lines.map(\.text)
        boldTitles = current == .back ? AlbumRecognizer.boldTitles(lines) : []
        let found: [ItemDraft]
        if current == .front {
            frontLines = lines
            found = await AlbumRecognizer.findFront(lines, photo: image, kind: kind)
        } else {
            found = await AlbumRecognizer.findBack(lines, kind: kind, artistHint: nil, frontLines: frontLines)
        }
        results = AlbumRecognizer.combine(new: found, old: results, fromBack: current == .back)
        chosen = results.first?.id
        if found.isEmpty {
            message = current == .front ? String(localized: "Nichts gefunden. Versuche es mit der Rückseite.")
                : String(localized: "Nichts gefunden. Näher heran, Spiegelungen vermeiden und noch einmal aufnehmen.")
            if current == .front { side = .back }
        }
    }

    private func add() async {
        guard let draft = results.first(where: { $0.id == chosen }) else { return }
        adding = true
        var cover: Data?
        if let url = draft.coverURL { cover = await lookup.coverData(from: url) }
        let item = Item.make(from: draft, kind: kind, cover: cover)
        item.isWishlist = wishlist
        context.insert(item)
        TrackList.fetchIfNeeded(item)
        TitleCues.added(item)
        try? context.save()
        onAdded(item)
        adding = false
        // Bereit für die nächste Platte.
        results = []; chosen = nil; texts = []; boldTitles = []; frontLines = []; preview = nil; side = .front
        message = String(localized: "✓ „\(item.title)“ hinzugefügt – nächste Platte fotografieren")
    }
}
