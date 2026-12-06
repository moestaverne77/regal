import ImageIO
import SwiftUI

/// Verkleinerte Vorschaubilder, damit Raster und Listen flüssig bleiben.
enum ThumbCache {
    private static let cache = NSCache<NSString, PlatformImage>()

    static func image(for item: Item, maxPixel: CGFloat = 400) -> PlatformImage? {
        guard let data = item.coverData else { return nil }
        let key = "\(item.uid)-\(data.count)-\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary) else { return nil }
        let img = PlatformImage(cgImage: cg)
        cache.setObject(img, forKey: key)
        return img
    }
}

struct ItemCoverView: View {
    let item: Item
    var maxPixel: CGFloat = 400

    var body: some View {
        Group {
            if let image = ThumbCache.image(for: item, maxPixel: maxPixel) {
                Image(platform: image).resizable().scaledToFit()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(.quaternary)
                    Image(systemName: item.kind.symbol).font(.largeTitle).foregroundStyle(.secondary)
                }
                .aspectRatio(item.kind.coverAspect, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(radius: 2, y: 1)
    }
}
