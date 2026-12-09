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
    /// Darstellung-Menü: Cover mit abweichendem Format ganz zeigen (an) oder die Kachel füllen und beschneiden (aus).
    @AppStorage("coverShowFull") private var showFull = true
    var body: some View {
        Color.clear
            .aspectRatio(item.kind.coverAspect, contentMode: .fit)
            .overlay {
                if let image = CoverCache.image(for: item) {
                    let r = image.size.height > 0 ? image.size.width / image.size.height : item.kind.coverAspect
                    // Weicht das Format deutlich ab, das ganze Bild zeigen statt die Seiten abzuschneiden.
                    if showFull && abs(r / item.kind.coverAspect - 1) > 0.08 {
                        ZStack {
                            Rectangle().fill(.quaternary)
                            Image(platform: image).resizable().scaledToFit()
                        }
                    } else {
                        Image(platform: image).resizable().scaledToFill()
                    }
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
