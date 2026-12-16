import CoreGraphics
import SceneKit

/// Detailreiche 3D-Videohülle (DVD und Blu-ray): Kunststoffgehäuse mit abgerundeten Kanten, eingelegtes Cover mit
/// Rand, Scharnierwulst, glänzende Folie, bedruckter Rücken und Rückseite. Plattformneutral (Mac und iOS).
enum DiscCase {
    static func applies(_ kind: MediaKind) -> Bool { kind == .dvd || kind == .bluray }

    /// DVD-Hüllen sind schwarz, Blu-ray-Hüllen blau.
    static func caseRGB(_ kind: MediaKind) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        kind == .bluray ? (0.02, 0.22, 0.55) : (0.06, 0.06, 0.07)
    }

    /// `cover` und `spine` sind Bilder (NSImage/UIImage) oder Farben; `cover == nil` ergibt eine graue Fläche.
    static func build(kind: MediaKind, depth d: CGFloat, cover: Any?, spine: Any) -> SCNNode {
        let w = CGFloat(kind.coverAspect)
        let c = caseRGB(kind)

        func plastic(_ contents: Any, specular: CGFloat = 0.55, shininess: CGFloat = 0.65) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .blinn
            m.diffuse.contents = contents
            m.specular.contents = CGColor(gray: specular, alpha: 1)
            m.shininess = shininess
            return m
        }
        let shell = plastic(CGColor(red: c.r, green: c.g, blue: c.b, alpha: 1))
        let box = SCNBox(width: w, height: 1, length: d, chamferRadius: 0.012)
        box.chamferSegmentCount = 3
        // vorn, rechts, hinten, links, oben, unten
        box.materials = [shell, shell, shell, plastic(spine, specular: 0.35, shininess: 0.5), shell, shell]
        let node = SCNNode(geometry: box)
        node.name = "book"

        // Eingelegtes Cover mit schmalem Rand; links bleibt Platz für den Scharnierwulst.
        let insetW = w - 0.05, insetH: CGFloat = 0.955
        let front = SCNPlane(width: insetW, height: insetH)
        front.materials = [plastic(cover ?? CGColor(gray: 0.28, alpha: 1), specular: 0.35, shininess: 0.55)]
        let frontNode = SCNNode(geometry: front)
        frontNode.simdPosition = SIMD3(Float(0.012), 0, Float(d / 2 + 0.0012))
        node.addChildNode(frontNode)

        // Glänzende Folie über dem Cover: nahezu durchsichtig, fängt nur das Licht.
        let sheen = SCNPlane(width: insetW, height: insetH)
        let sheenMaterial = SCNMaterial()
        sheenMaterial.lightingModel = .blinn
        sheenMaterial.diffuse.contents = CGColor(gray: 0, alpha: 0.04)
        sheenMaterial.specular.contents = CGColor(gray: 1, alpha: 1)
        sheenMaterial.shininess = 1
        sheenMaterial.writesToDepthBuffer = false
        sheen.materials = [sheenMaterial]
        let sheenNode = SCNNode(geometry: sheen)
        sheenNode.simdPosition = SIMD3(Float(0.012), 0, Float(d / 2 + 0.0024))
        node.addChildNode(sheenNode)

        // Scharnierwulst an der Rückenkante, wie bei der Amaray-Hülle.
        let hinge = SCNBox(width: 0.016, height: 0.96, length: 0.005, chamferRadius: 0.002)
        hinge.materials = [plastic(CGColor(red: c.r * 1.8, green: c.g * 1.8, blue: c.b * 1.8, alpha: 1), specular: 0.7, shininess: 0.8)]
        let hingeNode = SCNNode(geometry: hinge)
        hingeNode.simdPosition = SIMD3(Float(-w / 2 + 0.028), 0, Float(d / 2 + 0.0025))
        node.addChildNode(hingeNode)

        // Rückseite: gedruckte Hüllenrückseite.
        let back = SCNPlane(width: insetW, height: insetH)
        back.materials = [plastic(backImage(kind: kind, aspect: insetW / insetH), specular: 0.3, shininess: 0.5)]
        let backNode = SCNNode(geometry: back)
        backNode.simdPosition = SIMD3(Float(-0.012), 0, Float(-d / 2 - 0.0012))
        backNode.simdEulerAngles = SIMD3(0, Float.pi, 0)
        node.addChildNode(backNode)
        return node
    }

    /// Stilisierte Rückseite: Titelzeile, Textblöcke, Standbilder, Logoleiste und Strichcode (ohne Schrift, plattformneutral).
    static func backImage(kind: MediaKind, aspect: CGFloat) -> CGImage? {
        let h = 1000, w = Int(CGFloat(h) * aspect)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let c = caseRGB(kind)
        ctx.setFillColor(CGColor(red: c.r * 1.2 + 0.03, green: c.g * 1.2 + 0.03, blue: c.b * 1.2 + 0.03, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let W = CGFloat(w), H = CGFloat(h), m = W * 0.07
        ctx.setFillColor(CGColor(gray: 0.95, alpha: 0.92))
        ctx.fill(CGRect(x: m, y: H - 0.1 * H, width: W * 0.55, height: H * 0.04))           // Titelzeile
        ctx.setFillColor(CGColor(gray: 0.75, alpha: 0.55))
        for i in 0..<9 {                                                                         // Beschreibungstext
            let len = i == 8 ? 0.4 : (i % 3 == 2 ? 0.8 : 1.0)
            ctx.fill(CGRect(x: m, y: H * 0.77 - CGFloat(i) * H * 0.028, width: (W - 2 * m) * len, height: H * 0.011))
        }
        let still = (W - 2 * m - 2 * W * 0.02) / 3                                              // drei Standbilder
        for i in 0..<3 {
            ctx.setFillColor(CGColor(gray: 0.25 + 0.06 * CGFloat(i), alpha: 1))
            ctx.fill(CGRect(x: m + CGFloat(i) * (still + W * 0.02), y: H * 0.42, width: still, height: H * 0.17))
        }
        ctx.setFillColor(CGColor(gray: 0.75, alpha: 0.5))
        for i in 0..<4 { ctx.fill(CGRect(x: m, y: H * 0.36 - CGFloat(i) * H * 0.026, width: (W - 2 * m) * (i == 3 ? 0.5 : 0.9), height: H * 0.01)) }
        ctx.setFillColor(kind == .bluray ? CGColor(red: 0.1, green: 0.45, blue: 0.95, alpha: 1) : CGColor(gray: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H * 0.075))                               // Logoleiste
        ctx.setFillColor(CGColor(gray: 0.15, alpha: 1))
        for i in 0..<4 { ctx.fillEllipse(in: CGRect(x: m + CGFloat(i) * W * 0.075, y: H * 0.017, width: W * 0.05, height: W * 0.05)) }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))                                            // Strichcode
        let bx = W - m - W * 0.3, by = H * 0.1
        ctx.fill(CGRect(x: bx - 8, y: by - 8, width: W * 0.3 + 16, height: H * 0.095 + 16))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        var x = bx, seed: UInt64 = 7
        while x < bx + W * 0.3 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let bar = CGFloat(1 + (seed >> 60) % 4) * 1.6
            ctx.fill(CGRect(x: x, y: by, width: bar, height: H * 0.095))
            x += bar + CGFloat(1 + (seed >> 56) % 3) * 1.6
        }
        return ctx.makeImage()
    }
}
