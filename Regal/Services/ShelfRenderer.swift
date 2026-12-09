import AppKit
import Metal
import SceneKit

/// Rendert jeden Artikel einmal als echten 3D-Körper in ein transparentes Bild (für das 3D-Regal).
/// Die Bilder werden zwischengespeichert. SceneKit gilt seit macOS 26 als „veraltet“, funktioniert aber weiter.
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

    func image(kind: MediaKind, cover: Data?, uid: String, title: String, creator: String, pages: Int? = nil, angle: Int) async -> NSImage? {
        let key = "\(uid)-\(cover?.count ?? 0)-\(cover?.prefix(32).hashValue ?? 0)-\(kind.rawValue)-\(title.hashValue)-\(creator.hashValue)-\(pages ?? 0)-\(angle)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        await Task.yield()                                   // Oberfläche bleibt bedienbar
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = render(kind: kind, cover: cover, title: title, creator: creator, pages: pages, angle: Double(angle)) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private func render(kind: MediaKind, cover: Data?, title: String, creator: String, pages: Int?, angle: Double) -> NSImage? {
        guard let renderer else { return nil }
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let node = BookModel.node(kind: kind, cover: cover, title: title, creator: creator, pages: pages)
        node.eulerAngles = SCNVector3(0, CGFloat(angle * Double.pi / 180), 0)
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
        BookModel.addLights(to: scene)

        renderer.scene = scene
        renderer.pointOfView = cameraNode
        return renderer.snapshot(atTime: 0, with: CGSize(width: pixels, height: pixels), antialiasingMode: .multisampling4X)
    }
}
