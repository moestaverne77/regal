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
        if p.canLoadObject(ofClass: NSImage.self) {
            _ = p.loadObject(ofClass: NSImage.self) { object, _ in
                let png = (object as? NSImage).flatMap(Self.png)
                DispatchQueue.main.async { png.map(onCover) ?? onFail("Das Bild konnte nicht gelesen werden.") }
            }
            return true
        }
        if p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                Task {
                    var data: Data?
                    if let url {
                        if url.isFileURL { data = try? Data(contentsOf: url) }
                        else if let (d, _) = try? await URLSession.shared.data(from: url) { data = d }
                    }
                    let png = data.flatMap { NSImage(data: $0) }.flatMap(Self.png)
                    await MainActor.run { png.map(onCover) ?? onFail("Unter diesem Link liegt kein Bild.") }
                }
            }
            return true
        }
        return false
    }

    /// PNG, höchstens 1400 Pixel an der langen Seite.
    static func png(_ image: NSImage) -> Data? {
        guard let rep = image.representations.first else { return nil }
        let w = CGFloat(rep.pixelsWide > 0 ? rep.pixelsWide : Int(image.size.width))
        let h = CGFloat(rep.pixelsHigh > 0 ? rep.pixelsHigh : Int(image.size.height))
        guard w > 8, h > 8 else { return nil }
        let scale = min(1, 1400 / max(w, h))
        let size = NSSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        let out = NSImage(size: size)
        out.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        out.unlockFocus()
        guard let tiff = out.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }
}

extension View {
    func coverDrop(onCover: @escaping (Data) -> Void, onFail: @escaping (String) -> Void = { _ in }) -> some View {
        modifier(CoverDropModifier(onCover: onCover, onFail: onFail))
    }
}
