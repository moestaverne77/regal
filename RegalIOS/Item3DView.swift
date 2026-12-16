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
    /// Kameraabstand: kleiner = Artikel größer (iPad).
    var distance: Float = Coordinator.homeZ

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        let (scene, node) = Self.makeScene(kind: kind, cover: cover, title: title, creator: creator, pages: pages, tracks: tracks, summary: summary)
        view.scene = scene
        context.coordinator.home = distance
        context.coordinator.node = node
        context.coordinator.camera = scene.rootNode.childNodes.first { $0.camera != nil }
        context.coordinator.camera?.position.z = distance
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
        static let homeZ: Float = 6.6
        var home: Float = Coordinator.homeZ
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
            camera.runAction(.move(to: SCNVector3(0, 0, home), duration: 0.35))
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
        case .card: 0.03
        case .lego: 0.30
        case .comic: 0.05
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
        if DiscCase.applies(kind) {
            let c = DiscCase.caseRGB(kind)
            let caseColor = UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
            let dd = depth(kind, pages: pages)
            return DiscCase.build(kind: kind, depth: dd, cover: image, spine: spineImage(edge: caseColor, title: title, creator: creator, depth: dd))
        }
        let front = material(image ?? UIColor(white: 0.28, alpha: 1), lit: .blinn)
        front.specular.contents = UIColor(white: 0.25, alpha: 1)
        front.shininess = 0.4
        let d = depth(kind, pages: pages)
        let side = material(edge)
        let spine = material(spineImage(edge: edge, title: title, creator: creator, depth: d))
        // Rechts: Buchschnitt mit einzelnen Seiten (Buch), Hüllenöffnung mit angedeuteter Platte (LP), sonst einfarbig.
        let right = kind == .book ? material(pageEdges(board: edge, horizontal: true)) : (kind == .lp ? material(sleeveOpening(color: edge)) : side)
        let topBottom = kind == .book ? material(pageEdges(board: edge, horizontal: false)) : side
        let back = material(backImage(edge: edge, title: title, creator: creator, tracks: kind == .lp || kind == .cd ? tracks : "", summary: kind == .book ? summary : ""))

        let box = SCNBox(width: CGFloat(kind.coverAspect), height: 1, length: d, chamferRadius: 0)
        // vorn, rechts, hinten, links, oben, unten
        box.materials = [front, right, back, spine, topBottom, topBottom]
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

    /// Kante mit Titel; Seitenverhältnis wie die Kante selbst, damit die Schrift nicht verzerrt wird.
    private static func spineImage(edge: UIColor, title: String, creator: String, depth: CGFloat) -> UIImage {
        let k: CGFloat = depth < 0.075 ? 2.5 : 1
        let height: CGFloat = 640 * k
        let width = depth < 0.075 ? depth * height : max(48, depth * 640)
        var brightness: CGFloat = 0.5
        edge.getHue(nil, saturation: nil, brightness: &brightness, alpha: nil)
        let ink = brightness > 0.6 ? UIColor.black.withAlphaComponent(0.8) : UIColor.white.withAlphaComponent(0.95)
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            edge.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.white.withAlphaComponent(0.16).setFill()
            ctx.fill(CGRect(x: 0, y: height * 0.07, width: width, height: height * 0.016))
            ctx.fill(CGRect(x: 0, y: height * 0.914, width: width, height: height * 0.016))
            guard depth >= 0.03, !title.isEmpty else { return }
            let fs = min(width * 0.52, 56 * k)
            let text = NSMutableAttributedString(string: title, attributes: [
                .font: UIFont.systemFont(ofSize: fs, weight: .semibold), .foregroundColor: ink])
            if !creator.isEmpty {
                text.append(NSAttributedString(string: "    \(creator)", attributes: [
                    .font: UIFont.systemFont(ofSize: fs * 0.78, weight: .regular), .foregroundColor: ink.withAlphaComponent(0.72)]))
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
            let cg = ctx.cgContext
            cg.translateBy(x: width / 2, y: height / 2)
            cg.rotate(by: .pi / 2)                                       // Text läuft von oben nach unten
            let length = height - 130 * k
            text.draw(in: CGRect(x: -length / 2, y: -fs * 0.65, width: length, height: fs * 1.3))
        }
    }

    /// Buchschnitt: Papier mit feinen Linien für die einzelnen Seiten, an den Enden die Buchdeckel.
    private static func pageEdges(board: UIColor, horizontal: Bool) -> UIImage {
        let n: CGFloat = 512
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: n, height: n), format: format).image { ctx in
            UIColor(red: 0.95, green: 0.92, blue: 0.84, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: n, height: n))
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) & 0xFFFF) / 65535
            }
            let bw = n * 0.055
            var pos = bw
            while pos < n - bw {
                UIColor(red: 0.55, green: 0.50, blue: 0.40, alpha: 0.16 + rnd() * 0.22).setFill()
                ctx.fill(horizontal ? CGRect(x: pos, y: 0, width: 1, height: n) : CGRect(x: 0, y: pos, width: n, height: 1))
                pos += 3 + rnd() * 2.5
            }
            board.setFill()
            if horizontal {
                ctx.fill(CGRect(x: 0, y: 0, width: bw, height: n))
                ctx.fill(CGRect(x: n - bw, y: 0, width: bw, height: n))
            } else {
                ctx.fill(CGRect(x: 0, y: 0, width: n, height: bw))
                ctx.fill(CGRect(x: 0, y: n - bw, width: n, height: bw))
            }
        }
    }

    /// Offene Seite einer Plattenhülle: Schlitz mit dem dunklen Rand der Platte, die nicht herausschaut.
    private static func sleeveOpening(color: UIColor) -> UIImage {
        let w: CGFloat = 64, h: CGFloat = 1600
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            UIColor(white: 0.03, alpha: 1).setFill()
            ctx.fill(CGRect(x: w * 0.28, y: 0, width: w * 0.44, height: h))
            UIColor(white: 0.12, alpha: 1).setFill()
            ctx.fill(CGRect(x: w * 0.40, y: 0, width: w * 0.20, height: h))
            UIColor(white: 0.32, alpha: 0.75).setFill()
            ctx.fill(CGRect(x: w * 0.48, y: 0, width: w * 0.035, height: h))
            UIColor.black.withAlphaComponent(0.35).setFill()
            ctx.fill(CGRect(x: w * 0.28, y: 0, width: w * 0.04, height: h))
            ctx.fill(CGRect(x: w * 0.68, y: 0, width: w * 0.04, height: h))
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
