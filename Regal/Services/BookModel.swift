import AppKit
import SceneKit
import SwiftUI

/// Gemeinsamer 3D-Körper für Regalbilder (ShelfRenderer) und die Detailansicht (BookViewer).
enum BookModel {
    /// Dicke relativ zur Höhe 1.0 (leicht übertrieben, damit man die Kante sieht).
    static func depth(_ kind: MediaKind) -> CGFloat {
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

    /// Knoten „book“: Cover vorn, Rücken und Kanten in der Cover-Farbe, Buchseiten oben und unten.
    static func node(kind: MediaKind, cover: Data?, title: String = "", creator: String = "") -> SCNNode {
        let average = cover.map(averageColor) ?? NSColor(white: 0.35, alpha: 1)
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
        let spine = plain(spineImage(color: edge, title: title, creator: creator, depth: depth(kind)))
        let back = plain(edge)
        let paper = plain(NSColor(red: 0.93, green: 0.90, blue: 0.82, alpha: 1))
        let topBottom = kind == .book ? paper : plain(edge)

        let box = SCNBox(width: CGFloat(kind.coverAspect), height: 1, length: depth(kind), chamferRadius: 0)
        // Reihenfolge: vorn, rechts, hinten, links, oben, unten
        box.materials = [front, spine, back, spine, topBottom, topBottom]
        let node = SCNNode(geometry: box)
        node.name = "book"
        return node
    }

    static func addLights(to scene: SCNScene) {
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
    }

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

    /// Rücken: dunklere Cover-Farbe mit hellen Bändern und dem Titel (von oben nach unten gelesen, wie bei
    /// europäischen Büchern), dahinter der Autor in leichterer Schrift.
    static func spineImage(color: NSColor, title: String, creator: String, depth: CGFloat) -> NSImage {
        let width = max(48, depth * 640), height: CGFloat = 640
        let bright = (color.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0.5) > 0.6
        let ink = bright ? NSColor.black.withAlphaComponent(0.8) : NSColor.white.withAlphaComponent(0.95)
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            color.setFill()
            rect.fill()
            NSColor.white.withAlphaComponent(0.16).setFill()
            NSRect(x: 0, y: rect.height * 0.07, width: rect.width, height: rect.height * 0.016).fill()
            NSRect(x: 0, y: rect.height * 0.914, width: rect.width, height: rect.height * 0.016).fill()

            guard depth >= 0.06, !title.isEmpty else { return true }       // LPs sind zu dünn für Text
            let size = min(width * 0.46, 56)
            let text = NSMutableAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: ink])
            if !creator.isEmpty {
                text.append(NSAttributedString(string: "    \(creator)", attributes: [
                    .font: NSFont.systemFont(ofSize: size * 0.78, weight: .regular),
                    .foregroundColor: ink.withAlphaComponent(0.72)]))
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))

            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform()
            t.translateX(by: rect.midX, yBy: rect.midY)
            t.rotate(byDegrees: -90)                                       // Text läuft von oben nach unten
            t.concat()
            let length = rect.height - 130
            text.draw(in: NSRect(x: -length / 2, y: -size * 0.65, width: length, height: size * 1.3))
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
    }
}

/// Bühne für die große Ansicht: Das Buch wird aus dem Regal gezogen und dreht sich mit dem Cover nach vorn.
enum BookStage {
    static func scene(kind: MediaKind, cover: Data?, title: String, creator: String) -> (SCNScene, SCNNode) {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let book = BookModel.node(kind: kind, cover: cover, title: title, creator: creator)
        scene.rootNode.addChildNode(book)

        let camera = SCNCamera()
        camera.fieldOfView = 21
        camera.zNear = 0.1
        camera.zFar = 30
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0.12, 3.7)
        cameraNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(cameraNode)
        BookModel.addLights(to: scene)
        return (scene, book)
    }

    /// startX: Lage des angeklickten Rückens, −1 (ganz links) bis +1 (ganz rechts).
    static func pullOut(_ node: SCNNode, startX: CGFloat) {
        let sx = startX * 1.8
        node.position = SCNVector3(sx, 0, -2.0)
        node.eulerAngles = SCNVector3(0, CGFloat.pi / 2, 0)         // Rücken zeigt zum Betrachter
        node.scale = SCNVector3(0.5, 0.5, 0.5)

        let slide = SCNAction.group([.move(to: SCNVector3(sx, 0, 0.3), duration: 0.28),
                                     .scale(to: 0.75, duration: 0.28)])
        slide.timingMode = .easeIn
        let turn = SCNAction.group([.move(to: SCNVector3(0, 0, 0.5), duration: 0.6),
                                    .rotateTo(x: -0.05, y: 0.42, z: 0, duration: 0.6, usesShortestUnitArc: true),
                                    .scale(to: 1, duration: 0.6)])
        turn.timingMode = .easeInEaseOut
        node.runAction(.sequence([slide, turn]))
    }

    static func putBack(_ node: SCNNode, startX: CGFloat, completion: @escaping () -> Void) {
        let sx = startX * 1.8
        node.removeAllActions()
        let turn = SCNAction.group([.move(to: SCNVector3(sx, 0, 0.3), duration: 0.4),
                                    .rotateTo(x: 0, y: CGFloat.pi / 2, z: 0, duration: 0.4, usesShortestUnitArc: true),
                                    .scale(to: 0.75, duration: 0.4)])
        turn.timingMode = .easeInEaseOut
        let slide = SCNAction.group([.move(to: SCNVector3(sx, 0, -2.0), duration: 0.22),
                                     .scale(to: 0.5, duration: 0.22)])
        slide.timingMode = .easeOut
        node.runAction(.sequence([turn, slide, .run { _ in DispatchQueue.main.async(execute: completion) }]))
    }
}

struct BookSceneView: NSViewRepresentable {
    let kind: MediaKind
    let cover: Data?
    var title = ""
    var creator = ""
    let startX: CGFloat
    var closing: Bool
    var animated: Bool
    var onClosed: () -> Void

    final class Coordinator {
        var book: SCNNode?
        var closingStarted = false
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true                     // mit der Maus drehen, um Rücken und Rückseite zu sehen
        let (scene, book) = BookStage.scene(kind: kind, cover: cover, title: title, creator: creator)
        view.scene = scene
        context.coordinator.book = book
        if animated {
            BookStage.pullOut(book, startX: startX)
        } else {
            book.position = SCNVector3(0, 0, 0.5)
            book.eulerAngles = SCNVector3(-0.05, 0.42, 0)
        }
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        guard closing, !context.coordinator.closingStarted, let book = context.coordinator.book else { return }
        context.coordinator.closingStarted = true
        if animated { BookStage.putBack(book, startX: startX, completion: onClosed) } else { onClosed() }
    }
}
