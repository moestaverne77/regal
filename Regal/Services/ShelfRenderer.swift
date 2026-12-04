import AppKit
import Metal
import SceneKit

/// Rendert jeden Artikel einmal als echten 3D-Körper (Cover vorn, Rücken und Kanten aus der Cover-Farbe,
/// beleuchtet, leicht von oben gesehen) in ein transparentes Bild. Die Bilder werden zwischengespeichert.
/// Hinweis: SceneKit gilt seit macOS 26 als „veraltet“, funktioniert aber weiter (nur Compiler-Warnungen).
@MainActor
final class ShelfRenderer {
    static let shared = ShelfRenderer()

    private let cache = NSCache<NSString, NSImage>()
    private let renderer: SCNRenderer?
    private let pixels: CGFloat = 384

    private init() {
        cache.countLimit = 800
        renderer = MTLCreateSystemDefaultDevice().map { SCNRenderer(device: $0, options: nil) }
    }

    /// Dicke relativ zur Höhe 1.0 (leicht übertrieben, damit man die Kante sieht).
    private func depth(_ kind: MediaKind) -> CGFloat {
        switch kind {
        case .book: 0.20
        case .lp: 0.04
        case .cd: 0.08
        case .dvd: 0.10
        case .bluray: 0.09
        case .game: 0.10
        case .other: 0.30
        }
    }

    func image(kind: MediaKind, cover: Data?, uid: String, angle: Int) async -> NSImage? {
        let key = "\(uid)-\(cover?.count ?? 0)-\(cover?.prefix(32).hashValue ?? 0)-\(kind.rawValue)-\(angle)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        await Task.yield()                                   // Oberfläche bleibt bedienbar
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = render(kind: kind, cover: cover, angle: Double(angle)) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private func render(kind: MediaKind, cover: Data?, angle: Double) -> NSImage? {
        guard let renderer else { return nil }
        let w = CGFloat(kind.coverAspect), d = depth(kind)
        let average = cover.map(Self.averageColor) ?? NSColor(white: 0.35, alpha: 1)
        let edge = average.blended(withFraction: 0.45, of: .black) ?? average

        let front = SCNMaterial()
        front.lightingModel = .blinn
        front.diffuse.contents = cover.flatMap { NSImage(data: $0) } ?? NSColor(white: 0.28, alpha: 1)
        front.specular.contents = NSColor(white: 0.25, alpha: 1)
        front.shininess = 0.4

        func plain(_ contents: Any) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .lambert
            m.diffuse.contents = contents
            return m
        }
        let spine = plain(Self.spineImage(color: edge))
        let back = plain(edge)
        let paper = plain(NSColor(red: 0.93, green: 0.90, blue: 0.82, alpha: 1))
        let topBottom = kind == .book ? paper : plain(edge)

        let box = SCNBox(width: w, height: 1, length: d, chamferRadius: 0)
        // Reihenfolge: vorn, rechts, hinten, links, oben, unten
        box.materials = [front, spine, back, spine, topBottom, topBottom]

        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let node = SCNNode(geometry: box)
        node.eulerAngles = SCNVector3(0, CGFloat(angle * .pi / 180), 0)
        scene.rootNode.addChildNode(node)

        let camera = SCNCamera()
        camera.fieldOfView = 21
        camera.zNear = 0.1
        camera.zFar = 20
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0.42, 3.3)
        cameraNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 550
        scene.rootNode.addChildNode(ambient)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 850
        key.eulerAngles = SCNVector3(-0.7, -0.6, 0)         // von links oben
        scene.rootNode.addChildNode(key)

        renderer.scene = scene
        renderer.pointOfView = cameraNode
        return renderer.snapshot(atTime: 0, with: CGSize(width: pixels, height: pixels), antialiasingMode: .multisampling4X)
    }

    // MARK: Hilfen

    static func averageColor(_ data: Data) -> NSColor {
        guard let cg = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .darkGray }
        var px = [UInt8](repeating: 0, count: 4)
        px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    /// Rücken: dunklere Cover-Farbe mit zwei hellen Bändern (symmetrisch, daher richtungsunabhängig).
    static func spineImage(color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 512), flipped: false) { rect in
            color.setFill()
            rect.fill()
            NSColor.white.withAlphaComponent(0.16).setFill()
            NSRect(x: 0, y: rect.height * 0.07, width: rect.width, height: rect.height * 0.016).fill()
            NSRect(x: 0, y: rect.height * 0.914, width: rect.width, height: rect.height * 0.016).fill()
            return true
        }
    }
}
