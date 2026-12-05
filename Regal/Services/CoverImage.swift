import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// Verkleinert Cover auf ein vernünftiges Maß (JPEG, lange Seite höchstens 640 px).
/// Das reicht für Regal, 3D-Ansicht und Inspektor und spart gegenüber Originalen/PNG meist 90 %.
enum CoverImage {
    static let maxSide: CGFloat = 640
    static let quality: CGFloat = 0.78

    /// Komprimierte Daten, oder nil wenn die Eingabe kein Bild ist.
    static func compress(_ data: Data, maxSide: CGFloat = CoverImage.maxSide) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return jpeg(cg)
    }

    static func compress(_ cg: CGImage, maxSide: CGFloat = CoverImage.maxSide) -> Data? {
        let longest = CGFloat(max(cg.width, cg.height))
        guard longest > maxSide else { return jpeg(cg) }
        let s = maxSide / longest
        let w = Int((CGFloat(cg.width) * s).rounded()), h = Int((CGFloat(cg.height) * s).rounded())
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage().flatMap(jpeg)
    }

    private static func jpeg(_ cg: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// Wie `compress`, behält aber das Original, falls die Kompression nichts spart oder scheitert.
    static func optimized(_ data: Data) -> Data {
        guard let c = compress(data), c.count < data.count else { return data }
        return c
    }

    /// Verkleinert alle Cover einmal; liefert die gesparten Bytes.
    @MainActor
    static func shrinkAll(_ items: [Item]) -> Int {
        var saved = 0
        for item in items {
            guard let d = item.coverData, d.count > 60_000 else { continue }
            let o = optimized(d)
            if o.count < d.count { saved += d.count - o.count; item.coverData = o }
        }
        return saved
    }
}
