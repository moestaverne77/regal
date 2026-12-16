import AppKit
import SceneKit
import SwiftUI

/// Gemeinsamer 3D-Körper für Regalbilder (ShelfRenderer) und die Detailansicht (BookViewer).
enum BookModel {
    /// Dicke relativ zur Höhe 1.0 (leicht übertrieben, damit man die Kante sieht).
    static func depth(_ kind: MediaKind, pages: Int? = nil) -> CGFloat {
        switch kind {
        case .book:
            // Wie bei den Buchrücken: Die Dicke folgt der Seitenzahl (280 Seiten ≈ 0,25), leicht übertrieben.
            if let pages, pages > 0 { min(0.40, max(0.08, CGFloat(pages) / 1100)) } else { 0.20 }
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

    /// Knoten „book“: Cover vorn, Rücken und Kanten in der Cover-Farbe, Buchseiten oben und unten.
    static func node(kind: MediaKind, cover: Data?, title: String = "", creator: String = "", pages: Int? = nil, tracks: String = "", summary: String = "") -> SCNNode {
        let average = cover.map(averageColor) ?? NSColor(white: 0.35, alpha: 1)
        let edge = average.blended(withFraction: 0.45, of: .black) ?? average

        if DiscCase.applies(kind) {
            let c = DiscCase.caseRGB(kind)
            let caseColor = NSColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
            return DiscCase.build(kind: kind, depth: depth(kind, pages: pages), cover: cover.flatMap { NSImage(data: $0) },
                                  spine: spineImage(color: caseColor, title: title, creator: creator, depth: depth(kind, pages: pages)))
        }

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
        let spine = plain(spineImage(color: edge, title: title, creator: creator, depth: depth(kind, pages: pages)))
        let back = plain(backImage(kind: kind, edge: edge, title: title, creator: creator, tracks: tracks, summary: summary) ?? edge)
        let topBottom = kind == .book ? plain(pageEdges(board: edge, alongDepth: .vertical)) : plain(edge)
        // Bei Büchern ist rechts der Buchschnitt mit den einzelnen Seiten; der Rücken sitzt nur links.
        // Beschriftet ist nur die linke Kante. Rechts: Buchschnitt (Buch), Hüllenöffnung mit angedeuteter Platte (LP), sonst einfarbig.
        let right = kind == .book ? plain(pageEdges(board: edge, alongDepth: .horizontal)) : (kind == .lp ? plain(sleeveOpening(color: edge)) : plain(edge))

        let box = SCNBox(width: CGFloat(kind.coverAspect), height: 1, length: depth(kind, pages: pages), chamferRadius: 0)
        // Reihenfolge: vorn, rechts, hinten, links, oben, unten
        box.materials = [front, right, back, spine, topBottom, topBottom]
        let node = SCNNode(geometry: box)
        node.name = "book"
        return node
    }

    /// Offene Seite einer Plattenhülle: Schlitz mit dem dunklen Rand der Platte, die nicht herausschaut.
    static func sleeveOpening(color: NSColor) -> NSImage {
        let w: CGFloat = 64, h: CGFloat = 1600
        return NSImage(size: NSSize(width: w, height: h), flipped: false) { rect in
            color.setFill()
            rect.fill()
            let slit = NSRect(x: w * 0.28, y: 0, width: w * 0.44, height: h)
            NSColor(white: 0.03, alpha: 1).setFill()
            slit.fill()
            // Die Platte: schmaler, minimal hellerer Streifen tief im Schlitz mit einem Glanzstreifen.
            NSColor(white: 0.12, alpha: 1).setFill()
            NSRect(x: w * 0.40, y: 0, width: w * 0.20, height: h).fill()
            NSColor(white: 0.32, alpha: 0.75).setFill()
            NSRect(x: w * 0.48, y: 0, width: w * 0.035, height: h).fill()
            // Schatten an den Schlitzrändern
            NSColor.black.withAlphaComponent(0.35).setFill()
            NSRect(x: w * 0.28, y: 0, width: w * 0.04, height: h).fill()
            NSRect(x: w * 0.68, y: 0, width: w * 0.04, height: h).fill()
            return true
        }
    }

    /// Rückseite einer LP oder CD mit der Titelliste; ohne Titelliste bleibt sie einfarbig.
    /// Rückseite eines Buchs mit der Inhaltsangabe wie auf dem Buchrücken-Klappentext.
    static func bookBack(edge: NSColor, title: String, creator: String, summary: String) -> NSImage? {
        var text = summary.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (a, b) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">")] {
            text = text.replacingOccurrences(of: a, with: b)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let w: CGFloat = 820, h: CGFloat = 1240
        let base = edge.blended(withFraction: 0.1, of: .black) ?? edge
        let bright = (base.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0.5) > 0.6
        let ink = bright ? NSColor.black.withAlphaComponent(0.88) : NSColor.white.withAlphaComponent(0.94)
        let soft = ink.withAlphaComponent(0.65)
        let m: CGFloat = 76
        let top: CGFloat = 330
        let box = NSSize(width: w - 2 * m, height: h - top - m)
        let para = NSMutableParagraphStyle(); para.alignment = .natural; para.lineSpacing = 4
        // Schrift so groß wie möglich, solange der Text in die Fläche passt; sehr lange Texte werden gekürzt.
        var size: CGFloat = 38
        var shown = text
        func attributed(_ s: String, _ pt: CGFloat) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: pt), .foregroundColor: ink, .paragraphStyle: para])
        }
        func fits(_ s: String, _ pt: CGFloat) -> Bool {
            attributed(s, pt).boundingRect(with: box, options: [.usesLineFragmentOrigin]).height <= box.height
        }
        while size > 20, !fits(shown, size) { size -= 2 }
        if !fits(shown, size) {
            var cut = shown.count
            while cut > 40, !fits(String(shown.prefix(cut)) + "…", size) { cut -= 40 }
            shown = String(shown.prefix(cut)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return NSImage(size: NSSize(width: w, height: h), flipped: true) { rect in
            base.setFill(); rect.fill()
            let head = NSMutableParagraphStyle(); head.lineBreakMode = .byWordWrapping
            (title as NSString).draw(in: NSRect(x: m, y: m, width: w - 2 * m, height: 130),
                                     withAttributes: [.font: NSFont.systemFont(ofSize: 50, weight: .bold), .foregroundColor: ink, .paragraphStyle: head])
            (creator as NSString).draw(in: NSRect(x: m, y: m + 136, width: w - 2 * m, height: 44),
                                       withAttributes: [.font: NSFont.systemFont(ofSize: 34), .foregroundColor: soft])
            soft.setFill()
            NSRect(x: m, y: top - 40, width: w - 2 * m, height: 2).fill()
            attributed(shown, size).draw(with: NSRect(x: m, y: top, width: box.width, height: box.height), options: [.usesLineFragmentOrigin])
            return true
        }
    }

    static func backImage(kind: MediaKind, edge: NSColor, title: String, creator: String, tracks: String, summary: String = "") -> NSImage? {
        if kind == .book { return bookBack(edge: edge, title: title, creator: creator, summary: summary) }
        guard kind == .lp || kind == .cd else { return nil }
        let list = TrackList.decode(tracks)
        guard !list.isEmpty else { return nil }
        let n: CGFloat = 1024
        let base = edge.blended(withFraction: 0.1, of: .black) ?? edge
        let bright = (base.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0.5) > 0.6
        let ink = bright ? NSColor.black.withAlphaComponent(0.85) : NSColor.white.withAlphaComponent(0.92)
        let soft = ink.withAlphaComponent(0.6)
        return NSImage(size: NSSize(width: n, height: n), flipped: true) { rect in
            base.setFill(); rect.fill()
            let m: CGFloat = 70
            let head = NSMutableParagraphStyle(); head.lineBreakMode = .byTruncatingTail
            (title as NSString).draw(in: NSRect(x: m, y: m, width: n - 2 * m, height: 56),
                                     withAttributes: [.font: NSFont.systemFont(ofSize: 46, weight: .bold), .foregroundColor: ink, .paragraphStyle: head])
            (creator as NSString).draw(in: NSRect(x: m, y: m + 58, width: n - 2 * m, height: 40),
                                       withAttributes: [.font: NSFont.systemFont(ofSize: 32, weight: .regular), .foregroundColor: soft, .paragraphStyle: head])
            soft.setFill()
            NSRect(x: m, y: m + 112, width: n - 2 * m, height: 2).fill()

            let columns = list.count > 14 ? 2 : 1
            let rows = Int((Double(list.count) / Double(columns)).rounded(.up))
            let top = m + 140, avail = n - top - m
            let lineH = min(50, avail / CGFloat(rows))
            let font = NSFont.systemFont(ofSize: lineH * 0.6, weight: .regular)
            let mono = NSFont.monospacedDigitSystemFont(ofSize: lineH * 0.55, weight: .regular)
            let colW = (n - 2 * m - CGFloat(columns - 1) * 40) / CGFloat(columns)
            let tail = NSMutableParagraphStyle(); tail.lineBreakMode = .byTruncatingTail
            let right = NSMutableParagraphStyle(); right.alignment = .right
            for (i, t) in list.enumerated() {
                let col = i / rows, row = i % rows
                let x = m + CGFloat(col) * (colW + 40), y = top + CGFloat(row) * lineH
                (t.position as NSString).draw(in: NSRect(x: x, y: y, width: 56, height: lineH),
                                              withAttributes: [.font: mono, .foregroundColor: soft])
                (t.title as NSString).draw(in: NSRect(x: x + 60, y: y, width: colW - 60 - 80, height: lineH),
                                           withAttributes: [.font: font, .foregroundColor: ink, .paragraphStyle: tail])
                (t.duration as NSString).draw(in: NSRect(x: x + colW - 76, y: y, width: 76, height: lineH),
                                              withAttributes: [.font: mono, .foregroundColor: soft, .paragraphStyle: right])
            }
            return true
        }
    }

    enum Axis { case horizontal, vertical }

    /// Buchschnitt: Papier mit feinen Linien für die einzelnen Seiten, an den Enden die Buchdeckel.
    /// `.horizontal`: die Tiefe läuft quer (rechte Seite); `.vertical`: die Tiefe läuft von oben nach unten (oben/unten).
    static func pageEdges(board: NSColor, alongDepth axis: Axis) -> NSImage {
        let n: CGFloat = 512
        return NSImage(size: NSSize(width: n, height: n), flipped: false) { rect in
            NSColor(red: 0.95, green: 0.92, blue: 0.84, alpha: 1).setFill()
            rect.fill()
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) & 0xFFFF) / 65535
            }
            let boardWidth: CGFloat = n * 0.055
            var pos = boardWidth
            while pos < n - boardWidth {
                let line = NSColor(red: 0.55, green: 0.50, blue: 0.40, alpha: 0.16 + rnd() * 0.22)
                line.setFill()
                switch axis {
                case .horizontal: NSRect(x: pos, y: 0, width: 1, height: n).fill()
                case .vertical: NSRect(x: 0, y: pos, width: n, height: 1).fill()
                }
                pos += 3 + rnd() * 2.5
            }
            board.setFill()
            switch axis {
            case .horizontal:
                NSRect(x: 0, y: 0, width: boardWidth, height: n).fill()
                NSRect(x: n - boardWidth, y: 0, width: boardWidth, height: n).fill()
            case .vertical:
                NSRect(x: 0, y: 0, width: n, height: boardWidth).fill()
                NSRect(x: 0, y: n - boardWidth, width: n, height: boardWidth).fill()
            }
            return true
        }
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
        // Sehr dünne Kanten (LP) bekommen ein höher aufgelöstes Bild im richtigen Seitenverhältnis, damit die Schrift nicht gestaucht wird.
        let k: CGFloat = depth < 0.075 ? 2.5 : 1
        let height: CGFloat = 640 * k
        let width = depth < 0.075 ? depth * height : max(48, depth * 640)
        let bright = (color.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0.5) > 0.6
        let ink = bright ? NSColor.black.withAlphaComponent(0.8) : NSColor.white.withAlphaComponent(0.95)
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            color.setFill()
            rect.fill()
            NSColor.white.withAlphaComponent(0.16).setFill()
            NSRect(x: 0, y: rect.height * 0.07, width: rect.width, height: rect.height * 0.016).fill()
            NSRect(x: 0, y: rect.height * 0.914, width: rect.width, height: rect.height * 0.016).fill()

            guard depth >= 0.03, !title.isEmpty else { return true }
            let size = min(width * 0.52, 56 * k)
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
            let length = rect.height - 130 * k
            text.draw(in: NSRect(x: -length / 2, y: -size * 0.65, width: length, height: size * 1.3))
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
    }
}

/// Bühne für die große Ansicht: Das Buch wird aus dem Regal gezogen und dreht sich mit dem Cover nach vorn.
enum BookStage {
    static func scene(kind: MediaKind, cover: Data?, title: String, creator: String, pages: Int? = nil, tracks: String = "", summary: String = "") -> (SCNScene, SCNNode) {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let book = BookModel.node(kind: kind, cover: cover, title: title, creator: creator, pages: pages, tracks: tracks, summary: summary)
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

    static let cameraZ: CGFloat = 3.7
    static let fov: CGFloat = 21
    static let restPosition = SCNVector3(0, 0.07, 0.5)
    /// Das Buch füllt nur etwa zwei Drittel der Fläche, damit unten Platz für die Leiste bleibt.
    static let restScale: CGFloat = 0.78
    static let restAngles = SCNVector3(-0.05, 0.42, 0)

    /// Wo und wie groß das Buch im Regal liegt – umgerechnet in Bühnenkoordinaten.
    struct Origin {
        var position: SCNVector3
        var angles: SCNVector3
        var scale: CGFloat
    }

    /// `frame` liegt in Punkten innerhalb der Fläche `container`. Das Buch wird auf der Ebene z = −0.5
    /// so platziert und skaliert, dass es genau über dem Regalplatz liegt.
    static func origin(frame: CGRect?, container: CGSize, spine: Bool) -> Origin {
        let facing = SCNVector3(0, spine ? CGFloat.pi / 2 : 0, 0)
        guard let f = frame, container.width > 1, container.height > 1 else {
            return Origin(position: SCNVector3(0, -0.2, -2.0), angles: facing, scale: 0.5)
        }
        let z: CGFloat = -0.5
        let worldHeight = 2 * (cameraZ - z) * tan(fov / 2 * CGFloat.pi / 180)
        let perPoint = worldHeight / container.height
        let x = (f.midX - container.width / 2) * perPoint
        let y = -(f.midY - container.height / 2) * perPoint
        let fill: CGFloat = spine ? 1.0 : 0.82            // Zellen im Regal haben etwas Luft um das Bild
        return Origin(position: SCNVector3(x, y, z), angles: facing, scale: max(0.05, f.height * perPoint * fill))
    }

    /// Das Buch kommt aus seinem Regalplatz, wächst und dreht sich mit dem Cover nach vorn.
    static func pullOut(_ node: SCNNode, from origin: Origin, delay: TimeInterval = 0) {
        node.removeAllActions()
        node.position = origin.position
        node.eulerAngles = origin.angles
        node.scale = SCNVector3(origin.scale, origin.scale, origin.scale)
        let move = SCNAction.group([
            .move(to: restPosition, duration: 0.65),
            .rotateTo(x: restAngles.x, y: restAngles.y, z: restAngles.z, duration: 0.65, usesShortestUnitArc: true),
            .scale(to: restScale, duration: 0.65),
        ])
        move.timingMode = .easeInEaseOut
        let settle = SCNAction.sequence([move, .run { startWiggle($0) }])
        node.runAction(delay > 0 ? .sequence([.wait(duration: delay), settle]) : settle)
    }

    /// Das Buch wippt in der Ruhelage leicht hin und her (wie in der iPhone-App); Anfassen hält es an.
    static func startWiggle(_ node: SCNNode) {
        guard node.action(forKey: "wiggle") == nil else { return }
        let a = SCNAction.rotateTo(x: restAngles.x + 0.05, y: restAngles.y - 0.22, z: 0, duration: 2.0, usesShortestUnitArc: true)
        let b = SCNAction.rotateTo(x: restAngles.x - 0.03, y: restAngles.y + 0.22, z: 0, duration: 2.0, usesShortestUnitArc: true)
        a.timingMode = .easeInEaseOut
        b.timingMode = .easeInEaseOut
        node.runAction(.repeatForever(.sequence([a, b])), forKey: "wiggle")
    }

    /// Während des Wippens darf man das Buch greifen; nur eine laufende Ein-/Ausblend-Bewegung sperrt.
    static func isBusy(_ node: SCNNode) -> Bool { node.hasActions && node.action(forKey: "wiggle") == nil }

    /// Genau die Umkehrung: Das Buch schrumpft und kehrt an seinen Regalplatz zurück.
    static func putBack(_ node: SCNNode, to origin: Origin, duration: TimeInterval = 0.65, completion: @escaping () -> Void) {
        node.removeAllActions()
        let move = SCNAction.group([
            .move(to: origin.position, duration: duration),
            .rotateTo(x: origin.angles.x, y: origin.angles.y, z: origin.angles.z, duration: duration, usesShortestUnitArc: true),
            .scale(to: origin.scale, duration: duration),
        ])
        move.timingMode = .easeInEaseOut
        node.runAction(.sequence([move, .run { _ in DispatchQueue.main.async(execute: completion) }]))
    }
}

/// Ein Klick schließt die Ansicht (auf dem Buch und daneben); Ziehen dreht weiterhin das Buch.
final class StageView: SCNView {
    var onBackgroundClick: () -> Void = {}
    override var acceptsFirstResponder: Bool { true }

    /// Beim Öffnen übernimmt die Ansicht den Tastaturfokus. Sonst bleibt er womöglich in einem Textfeld des
    /// Informationsbereichs, und die Pfeiltasten bewegen dort den Cursor, statt zwischen den Büchern zu blättern.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }

    /// Das Buch, das sich mit der Maus drehen lässt.
    var target: () -> SCNNode? = { nil }
    private var downPoint: NSPoint?
    private var resume: DispatchWorkItem?

    /// Nach dem Loslassen kehrt das Buch sanft in die Ruhelage zurück und wippt wieder.
    private func pause(_ node: SCNNode) {
        node.removeAction(forKey: "wiggle")
        resume?.cancel()
        let work = DispatchWorkItem { [weak self, weak node] in
            guard let node, node.parent != nil, !BookStage.isBusy(node), self?.window != nil else { return }
            let back = SCNAction.rotateTo(x: BookStage.restAngles.x, y: BookStage.restAngles.y, z: 0, duration: 0.7, usesShortestUnitArc: true)
            back.timingMode = .easeInEaseOut
            node.runAction(.sequence([back, .run { BookStage.startWiggle($0) }]), forKey: "settle")
        }
        resume = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    /// Ziehen dreht das Buch um die senkrechte und die waagerechte Achse. Weil die Drehung am Buch selbst liegt,
    /// dreht „Zurückstellen“ sie in einer Bewegung mit dem Verkleinern zurück.
    override func mouseDragged(with event: NSEvent) {
        guard let node = target(), !BookStage.isBusy(node) else { return }
        pause(node)
        let yaw = Float(event.deltaX) * 0.012, pitch = Float(event.deltaY) * 0.012
        let q = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0))
        node.simdOrientation = q * node.simdOrientation
    }

    /// Kneifen zoomt das Buch (die Größe liegt ebenfalls am Buch und läuft beim Zurückstellen mit zurück).
    override func magnify(with event: NSEvent) {
        guard let node = target(), !BookStage.isBusy(node) else { return }
        pause(node)
        let s = max(0.3, min(2.5, Float(node.scale.x) * (1 + Float(event.magnification))))
        node.scale = SCNVector3(CGFloat(s), CGFloat(s), CGFloat(s))
    }

    /// Zwei-Finger-Wischen auf dem Trackpad würde sonst die Kamera verschieben; das Buch soll stehen bleiben.
    /// Drehen geht weiter per Ziehen, Zoomen per Kneifen.
    override func scrollWheel(with event: NSEvent) {}

    override func mouseDown(with event: NSEvent) {
        downPoint = event.locationInWindow
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        guard let down = downPoint else { return }
        downPoint = nil
        let up = event.locationInWindow
        guard hypot(up.x - down.x, up.y - down.y) < 4 else { return }
        onBackgroundClick()                                  // ein Klick (ohne Ziehen) stellt das Buch zurück, auch auf dem Buch
    }
}

struct BookSceneView: NSViewRepresentable {
    let itemID: String
    let kind: MediaKind
    let cover: Data?
    var title = ""
    var creator = ""
    var pages: Int?
    var tracks = ""
    var summary = ""
    var frames: () -> [String: CGRect]
    var spineFacing: Bool
    var closing: Bool
    var animated: Bool
    var onClosed: () -> Void
    var onBackgroundClick: () -> Void

    final class Coordinator {
        var book: SCNNode?
        var currentID = ""
        var closingStarted = false
        var scene: SCNScene?
        var tracks = ""
        var summary = ""
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Rechnet den Regalrahmen (Fensterkoordinaten, oben links) in die Koordinaten dieser Ansicht um –
    /// direkt aus der Ansicht selbst, damit Seitenleiste und Titelleiste keine Rolle spielen.
    private func origin(for id: String, in view: NSView) -> BookStage.Origin {
        var local: CGRect?
        if let g = frames()[id], let content = view.window?.contentView {
            let r = view.convert(view.bounds, to: nil)                    // Ursprung unten links
            let topLeft = CGPoint(x: r.minX, y: content.frame.height - r.maxY)
            local = g.offsetBy(dx: -topLeft.x, dy: -topLeft.y)
        }
        return BookStage.origin(frame: local, container: view.bounds.size, spine: spineFacing)
    }

    func makeNSView(context: Context) -> SCNView {
        let view = StageView()
        view.backgroundColor = .clear
        // Weniger Rechenlast (die Fläche füllt das ganze Fenster) und gleichmäßiger Takt, damit Aktionen nicht ruckeln.
        view.antialiasingMode = .multisampling2X
        view.rendersContinuously = true
        view.preferredFramesPerSecond = 60
        view.isJitteringEnabled = false
        view.allowsCameraControl = false                    // gedreht wird das Buch selbst (StageView), damit es beim Zurückstellen sanft zurückdreht
        view.target = { [weak c = context.coordinator] in c?.book }
        view.onBackgroundClick = onBackgroundClick
        let (scene, book) = BookStage.scene(kind: kind, cover: cover, title: title, creator: creator, pages: pages, tracks: tracks, summary: summary)
        view.scene = scene
        let c = context.coordinator
        c.book = book; c.scene = scene; c.currentID = itemID; c.tracks = tracks; c.summary = summary
        if animated {
            // Erst nach dem ersten Layout, sonst ist die Größe der Ansicht noch 0.
            book.isHidden = true
            let id = itemID
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.layoutSubtreeIfNeeded()
                book.isHidden = false
                BookStage.pullOut(book, from: self.origin(for: id, in: view))
            }
        } else {
            book.position = BookStage.restPosition
            book.eulerAngles = BookStage.restAngles
            book.scale = SCNVector3(BookStage.restScale, BookStage.restScale, BookStage.restScale)
        }
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        (view as? StageView)?.onBackgroundClick = onBackgroundClick
        guard let book = c.book, let scene = c.scene else { return }

        if closing {
            guard !c.closingStarted else { return }
            c.closingStarted = true
            if animated { BookStage.putBack(book, to: origin(for: c.currentID, in: view), completion: onClosed) } else { onClosed() }
            return
        }

        // Durchblättern: das alte Buch geht zurück ins Regal, das neue kommt gleichzeitig heraus.
        if itemID != c.currentID {
            let oldOrigin = origin(for: c.currentID, in: view)
            let next = BookModel.node(kind: kind, cover: cover, title: title, creator: creator, pages: pages, tracks: tracks, summary: summary)
            scene.rootNode.addChildNode(next)
            if animated {
                // Das alte Buch geht zügig zurück, das neue folgt mit kurzem Versatz – so überlappen sie kaum.
                BookStage.putBack(book, to: oldOrigin, duration: 0.5) { book.removeFromParentNode() }
                BookStage.pullOut(next, from: origin(for: itemID, in: view), delay: 0.22)
            } else {
                book.removeFromParentNode()
                next.position = BookStage.restPosition
                next.eulerAngles = BookStage.restAngles
                next.scale = SCNVector3(BookStage.restScale, BookStage.restScale, BookStage.restScale)
            }
            c.book = next
            c.currentID = itemID
            c.tracks = tracks; c.summary = summary
        } else if tracks != c.tracks || summary != c.summary {
            // Titelliste oder Inhaltsangabe ist inzwischen angekommen: Rückseite des Buchs neu zeichnen.
            c.tracks = tracks; c.summary = summary
            let edge = (cover.map(BookModel.averageColor) ?? NSColor(white: 0.35, alpha: 1)).blended(withFraction: 0.45, of: .black) ?? .darkGray
            if let image = BookModel.backImage(kind: kind, edge: edge, title: title, creator: creator, tracks: tracks, summary: summary),
               let materials = book.geometry?.materials, materials.count > 2 {
                materials[2].diffuse.contents = image
            }
        }
    }
}
