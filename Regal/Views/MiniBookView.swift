import AppKit
import SceneKit
import SwiftUI

/// Kleine 3D-Ansicht für den Informationsbereich: wippt sanft von selbst, lässt sich mit der Maus drehen
/// und kehrt danach in die Ruhelage zurück (wie in der iPhone-App).
struct MiniBookView: NSViewRepresentable {
    let kind: MediaKind
    let cover: Data?
    var title = ""
    var creator = ""
    var pages: Int?
    var animated = true

    static let rest = SCNVector3(0.12, -0.45, 0)

    final class MiniView: SCNView {
        var node: SCNNode?
        var animated = true
        private var resume: DispatchWorkItem?

        func wiggle() {
            guard animated, let node, node.action(forKey: "wiggle") == nil else { return }
            let a = SCNAction.rotateTo(x: 0.16, y: -0.15, z: 0, duration: 1.8, usesShortestUnitArc: true)
            let b = SCNAction.rotateTo(x: 0.06, y: -0.75, z: 0, duration: 1.8, usesShortestUnitArc: true)
            a.timingMode = .easeInEaseOut
            b.timingMode = .easeInEaseOut
            node.runAction(.repeatForever(.sequence([a, b])), forKey: "wiggle")
        }

        override func mouseDragged(with event: NSEvent) {
            guard let node else { return }
            node.removeAllActions()
            resume?.cancel()
            let yaw = Float(event.deltaX) * 0.012, pitch = Float(event.deltaY) * 0.012
            node.simdOrientation = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0)) * node.simdOrientation
            let work = DispatchWorkItem { [weak self] in
                guard let self, let node = self.node, self.window != nil else { return }
                let back = SCNAction.rotateTo(x: MiniBookView.rest.x, y: MiniBookView.rest.y, z: 0, duration: 0.7, usesShortestUnitArc: true)
                back.timingMode = .easeInEaseOut
                node.runAction(.sequence([back, .run { _ in DispatchQueue.main.async { self.wiggle() } }]))
            }
            resume = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
        }

        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
    }

    func makeNSView(context: Context) -> MiniView {
        let view = MiniView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        view.preferredFramesPerSecond = 30
        view.animated = animated
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let node = BookModel.node(kind: kind, cover: cover, title: title, creator: creator, pages: pages)
        node.eulerAngles = Self.rest
        scene.rootNode.addChildNode(node)
        let camera = SCNCamera()
        camera.fieldOfView = 20
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, 3.6)
        scene.rootNode.addChildNode(cameraNode)
        BookModel.addLights(to: scene)
        view.scene = scene
        view.node = node
        // Läuft nur, solange sich etwas bewegt (spart Rechenleistung).
        view.rendersContinuously = animated
        view.isPlaying = animated
        view.wiggle()
        return view
    }

    func updateNSView(_ view: MiniView, context: Context) {}
}
