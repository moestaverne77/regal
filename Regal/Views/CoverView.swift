import AppKit
import SwiftUI

private enum CoverCache {
    static let cache = NSCache<NSString, PlatformImage>()
    static func image(for item: Item) -> PlatformImage? {
        guard let data = item.coverData else { return nil }
        let key = "\(item.persistentModelID.hashValue)-\(data.count)-\(data.prefix(64).hashValue)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let img = PlatformImage(data: data) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }
}

/// Ein Cover ist ein eigenständiges Objekt in der Sammlung – daher darf es eine Kontur haben.
struct CoverView: View {
    let item: Item
    var body: some View {
        Color.clear
            .aspectRatio(item.kind.coverAspect, contentMode: .fit)
            .overlay {
                if let image = CoverCache.image(for: item) {
                    Image(platform: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        Rectangle().fill(.quaternary)
                        Image(systemName: item.kind.symbol).font(.largeTitle).foregroundStyle(.secondary)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.separator) }
            .accessibilityHidden(true)
    }
}
