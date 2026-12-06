import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Nimmt ein eigenes Bild per Drag & Drop an (aus Finder, Safari, Vorschau …).
struct CoverDropModifier: ViewModifier {
    var onCover: (Data) -> Void
    var onFail: (String) -> Void = { _ in }
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: [.image, .fileURL, .url], isTargeted: $targeted) { providers in
                handle(providers)
            }
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                        .background(Color.accentColor.opacity(0.08))
                        .overlay { Label("Bild als Cover ablegen", systemImage: "photo.badge.plus").font(.headline) }
                        .allowsHitTesting(false)
                }
            }
    }

    private func handle(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first else { return false }
        // 1. Bilddaten direkt (Finder, Vorschau, Safari liefern meist PNG/JPEG/TIFF)
        if let id = p.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) {
            p.loadDataRepresentation(forTypeIdentifier: id) { data, _ in
                let png = data.flatMap { PlatformImage(data: $0) }.flatMap(Self.png)
                DispatchQueue.main.async { png.map(onCover) ?? onFail(String(localized: "Das Bild konnte nicht gelesen werden.")) }
            }
            return true
        }
        // 2. Datei oder Link
        if p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                Task {
                    var data: Data?
                    if let url {
                        if url.isFileURL {
                            let granted = url.startAccessingSecurityScopedResource()
                            data = try? Data(contentsOf: url)
                            if granted { url.stopAccessingSecurityScopedResource() }
                        } else if let (d, _) = try? await URLSession.shared.data(from: url) { data = d }
                    }
                    let png = data.flatMap { PlatformImage(data: $0) }.flatMap(Self.png)
                    await MainActor.run { png.map(onCover) ?? onFail(String(localized: "Hier liegt kein lesbares Bild.")) }
                }
            }
            return true
        }
        onFail(String(localized: "Dieses Ziehen wird nicht unterstützt."))
        return false
    }

    /// Komprimiertes JPEG, höchstens 640 Pixel an der langen Seite.
    nonisolated static func png(_ image: PlatformImage) -> Data? {
        guard let pixels = ImageTools.pixelSize(of: image) else { return nil }
        let w = pixels.width, h = pixels.height
        guard w > 8, h > 8 else { return nil }
        let scale = min(1, 1400 / max(w, h))
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        guard let data = ImageTools.resizedData(image, to: size) else { return nil }
        return CoverImage.compress(data)
    }
}

extension View {
    func coverDrop(onCover: @escaping (Data) -> Void, onFail: @escaping (String) -> Void = { _ in }) -> some View {
        modifier(CoverDropModifier(onCover: onCover, onFail: onFail))
    }
}
