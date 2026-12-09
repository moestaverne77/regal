import Metal
import SceneKit
import SwiftUI
import UIKit

/// Kleine 3D-Ansicht eines Artikels für die Detailseite: wippt sanft von selbst (lädt zum Anfassen ein),
/// lässt sich mit dem Finger in alle Richtungen drehen und kehrt danach gleitend in die Ruhelage zurück.
struct Item3DView: UIViewRepresentable {
    let kind: MediaKind
    let cover: Data?
    let title: String
    let creator: String
    let pages: Int?
    let tracks: String
    let summary: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        let (scene, node) = Self.makeScene(kind: kind, cover: cover, title: title, creator: creator, pages: pages, tracks: tracks, summary: summary)
        view.scene = scene
        context.coordinator.node = node
        context.coordinator.camera = scene.rootNode.childNodes.first { $0.camera != nil }
        node.eulerAngles = Coordinator.rest
        context.coordinator.startWiggle()

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:))))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.resetZoom))
        tap.numberOfTapsRequired = 2
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {}

    final class Coordinator: NSObject {
        static let rest = SCNVector3(0.12, -0.45, 0)
        static let homeZ: Float = 5.4
        var node: SCNNode?
        var camera: SCNNode?
        private var pinchStart: Float = Coordinator.homeZ
        private var resume: DispatchWorkItem?

        func startWiggle() {
            guard let node else { return }
            let a = SCNAction.rotateTo(x: 0.16, y: -0.15, z: 0, duration: 1.8, usesShortestUnitArc: true)
            let b = SCNAction.rotateTo(x: 0.06, y: -0.75, z: 0, duration: 1.8, usesShortestUnitArc: true)
            a.timingMode = .easeInEaseOut
            b.timingMode = .easeInEaseOut
            node.runAction(.repeatForever(.sequence([a, b])), forKey: "wiggle")
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard let camera else { return }
            if g.state == .began { pinchStart = camera.position.z; resume?.cancel(); node?.removeAllActions() }
            camera.position.z = min(7, max(2.6, pinchStart / Float(g.scale)))
            if g.state == .ended || g.state == .cancelled {
                let work = DispatchWorkItem { [weak self] in self?.settle() }
                resume = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
            }
        }

        /// Doppeltippen: Zoom zurück und in die Ruhelage.
        @objc func resetZoom() {
            guard let camera else { return }
            resume?.cancel()
            camera.runAction(.move(to: SCNVector3(0, 0, Self.homeZ), duration: 0.35))
            settle()
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let node, let view = g.view else { return }
            switch g.state {
            case .began:
                resume?.cancel()
                node.removeAllActions()
            case .changed:
                let t = g.translation(in: view)
                g.setTranslation(.zero, in: view)
                // Über die Orientierung drehen, damit jede Lage möglich ist (kein Gimbal-Lock).
                let yaw = simd_quatf(angle: Float(t.x) * 0.011, axis: SIMD3(0, 1, 0))
                let pitch = simd_quatf(angle: Float(t.y) * 0.011, axis: SIMD3(1, 0, 0))
                node.simdOrientation = yaw * pitch * node.simdOrientation
            case .ended, .cancelled, .failed:
                let work = DispatchWorkItem { [weak self] in self?.settle() }
                resume = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
            default: break
            }
        }

        private func settle() {
            guard let node else { return }
            let back = SCNAction.rotateTo(x: CGFloat(Self.rest.x), y: CGFloat(Self.rest.y), z: 0, duration: 0.7, usesShortestUnitArc: true)
            back.timingMode = .easeInEaseOut
            node.runAction(back, forKey: "settle") { [weak self] in self?.startWiggle() }
        }
    }

    // MARK: Szene

    static func makeScene(kind: MediaKind, cover: Data?, title: String, creator: String, pages: Int?, tracks: String, summary: String) -> (SCNScene, SCNNode) {
        let scene = SCNScene()
        let node = Self.node(kind: kind, cover: cover, title: title, creator: creator, pages: pages, tracks: tracks, summary: summary)
        scene.rootNode.addChildNode(node)

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 20       // schwacher Perspektiveneffekt: nichts verzerrt oder wird abgeschnitten
        camera.position = SCNVector3(0, 0, Coordinator.homeZ)
        scene.rootNode.addChildNode(camera)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 650
        scene.rootNode.addChildNode(ambient)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 900
        key.eulerAngles = SCNVector3(-0.7, -0.6, 0)
        scene.rootNode.addChildNode(key)
        return (scene, node)
    }

    // MARK: Standbild fürs Regal

    private static let cache = NSCache<NSString, UIImage>()
    private static let queue = DispatchQueue(label: "regal.item3d.snapshot", qos: .userInitiated)

    /// Rendert den Artikel einmal schräg von links (Dicke und Rücken sichtbar) als Bild mit durchsichtigem Hintergrund.
    static func snapshot(for item: Item) async -> UIImage? {
        let key = "\(item.uid)-\(item.coverData?.count ?? 0)-\(item.kind.rawValue)-\(item.pageCount ?? 0)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let (kind, cover, title, creator, pages) = (item.kind, item.coverData, item.title, item.creator, item.pageCount)
        let image: UIImage? = await withCheckedContinuation { cont in
            queue.async {
                let (scene, node) = makeScene(kind: kind, cover: cover, title: title, creator: creator, pages: pages, tracks: "", summary: "")
                node.eulerAngles = SCNVector3(0.08, -0.5, 0)
                scene.rootNode.childNodes.first { $0.camera != nil }?.position = SCNVector3(0, 0, 4.2)
                scene.background.contents = UIColor.clear
                guard let device = MTLCreateSystemDefaultDevice() else { cont.resume(returning: nil); return }
                let renderer = SCNRenderer(device: device, options: nil)
                renderer.scene = scene
                renderer.pointOfView = scene.rootNode.childNodes.first { $0.camera != nil }
                cont.resume(returning: renderer.snapshot(atTime: 0, with: CGSize(width: 360, height: 420), antialiasingMode: .multisampling4X))
            }
        }
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    // MARK: Körper

    static func depth(_ kind: MediaKind, pages: Int?) -> CGFloat {
        switch kind {
        case .book: if let pages, pages > 0 { min(0.40, max(0.08, CGFloat(pages) / 1100)) } else { 0.20 }
        case .lp: 0.04
        case .cd: 0.08
        case .dvd: 0.10
        case .bluray: 0.09
        case .game: 0.10
        case .boardgame: 0.22
        case .other: 0.30
        }
    }

    static func node(kind: MediaKind, cover: Data?, title: String, creator: String, pages: Int?, tracks: String, summary: String) -> SCNNode {
        let image = cover.flatMap { UIImage(data: $0) }
        let edge = (image.flatMap(average) ?? UIColor(white: 0.35, alpha: 1)).darker()

        func material(_ contents: Any, lit: SCNMaterial.LightingModel = .lambert) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = lit
            m.diffuse.contents = contents
            return m
        }
        let front = material(image ?? UIColor(white: 0.28, alpha: 1), lit: .blinn)
        front.specular.contents = UIColor(white: 0.25, alpha: 1)
        front.shininess = 0.4
        let side = material(edge)
        let spine = material(spineImage(edge: edge, title: title, creator: creator))
        let back = material(backImage(edge: edge, title: title, creator: creator, tracks: kind == .lp || kind == .cd ? tracks : "", summary: kind == .book ? summary : ""))

        let box = SCNBox(width: CGFloat(kind.coverAspect), height: 1, length: depth(kind, pages: pages), chamferRadius: 0)
        // vorn, rechts, hinten, links, oben, unten
        box.materials = [front, side, back, spine, side, side]
        let n = SCNNode(geometry: box)
        n.name = "item"
        return n
    }

    private static func average(_ image: UIImage) -> UIColor? {
        guard let cg = image.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    private static func spineImage(edge: UIColor, title: String, creator: String) -> UIImage {
        // Die Kante ist hoch und schmal; der Text läuft von oben nach unten.
        let size = CGSize(width: 128, height: 512)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            edge.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.translateBy(x: size.width, y: 0)
            cg.rotate(by: .pi / 2)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let text = creator.isEmpty ? title : "\(title) – \(creator)"
            (text as NSString).draw(in: CGRect(x: 24, y: 38, width: size.height - 48, height: 60),
                                    withAttributes: [.font: UIFont.boldSystemFont(ofSize: 44), .foregroundColor: UIColor.white.withAlphaComponent(0.92), .paragraphStyle: style])
        }
    }

    private static func backImage(edge: UIColor, title: String, creator: String, tracks: String, summary: String) -> UIImage {
        let size = CGSize(width: 512, height: 512)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            edge.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let white = UIColor.white
            (title as NSString).draw(in: CGRect(x: 36, y: 36, width: 440, height: 90),
                                     withAttributes: [.font: UIFont.boldSystemFont(ofSize: 34), .foregroundColor: white])
            (creator as NSString).draw(in: CGRect(x: 36, y: 124, width: 440, height: 40),
                                       withAttributes: [.font: UIFont.systemFont(ofSize: 26), .foregroundColor: white.withAlphaComponent(0.8)])
            var body = summary
            if !tracks.isEmpty {
                body = tracks.split(separator: "\n").prefix(14).map { line in
                    let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                    return f.count >= 2 ? "\(f[0])  \(f[1])" : String(line)
                }.joined(separator: "\n")
            }
            (body as NSString).draw(in: CGRect(x: 36, y: 180, width: 440, height: 300),
                                    withAttributes: [.font: UIFont.systemFont(ofSize: 22), .foregroundColor: white.withAlphaComponent(0.9)])
        }
    }
}

private extension UIColor {
    func darker() -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * 0.55, green: g * 0.55, blue: b * 0.55, alpha: 1)
    }
}

/// Regalzelle mit dem 3D-Standbild eines Artikels (bis das Bild fertig ist, das flache Cover).
struct Item3DThumb: View {
    let item: Item
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .shadow(color: .black.opacity(0.25), radius: 5, x: 3, y: 5)
            } else {
                ItemCoverView(item: item).opacity(0.5)
            }
        }
        .task(id: "\(item.uid)-\(item.coverData?.count ?? 0)-\(item.kind.rawValue)-\(item.pageCount ?? 0)") {
            image = await Item3DView.snapshot(for: item)
        }
    }
}
