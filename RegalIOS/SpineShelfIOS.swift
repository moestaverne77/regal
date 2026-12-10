import SwiftData
import SwiftUI
import UIKit

/// Maße und Farbe eines Buchrückens, stabil pro Artikel (wie am Mac).
enum IOSSpineStyle {
    private static let colors = NSCache<NSString, UIColor>()

    static func stableNumber(_ uid: String) -> Int {
        uid.utf8.reduce(7) { ($0 &* 31) &+ Int($1) } & 0x7fffffff
    }

    static func width(_ item: Item) -> CGFloat {
        switch item.kind {
        case .book: min(48, max(18, CGFloat(item.pageCount ?? 280) / 11))
        case .lp, .cd: 19
        case .dvd, .game: 21
        case .boardgame, .other, .lego: 38
        case .card: 12
        case .comic: 14
        case .bluray: 20
        }
    }

    static func height(_ item: Item) -> CGFloat {
        let variation = CGFloat(stableNumber(item.uid) % 28)
        switch item.kind {
        case .book: return 150 + variation
        case .lp: return 190
        case .cd: return 142
        case .dvd: return 172
        case .bluray: return 160
        case .game: return 168
        case .boardgame: return 175
        case .card: return 140
        case .lego: return 150
        case .comic: return 168
        case .other: return 120 + variation
        }
    }

    static func average(_ data: Data) -> UIColor {
        guard let cg = UIImage(data: data)?.cgImage else { return .darkGray }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .darkGray }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    static func isLight(_ color: UIColor) -> Bool {
        var brightness: CGFloat = 0.5
        color.getHue(nil, saturation: nil, brightness: &brightness, alpha: nil)
        return brightness > 0.62
    }

    static func color(_ item: Item) -> UIColor {
        let key = "\(item.uid)-\(item.coverData?.count ?? 0)" as NSString
        if let hit = colors.object(forKey: key) { return hit }
        let c: UIColor
        if let data = item.coverData {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            average(data).getRed(&r, green: &g, blue: &b, alpha: &a)
            c = UIColor(red: r * 0.88, green: g * 0.88, blue: b * 0.88, alpha: 1)
        } else {
            c = UIColor(hue: CGFloat(stableNumber(item.uid) % 360) / 360, saturation: 0.42, brightness: 0.62, alpha: 1)
        }
        colors.setObject(c, forKey: key)
        return c
    }
}

private struct IOSSpineView: View {
    let item: Item

    var body: some View {
        let w = IOSSpineStyle.width(item), h = IOSSpineStyle.height(item)
        let base = IOSSpineStyle.color(item)
        let ink: Color = IOSSpineStyle.isLight(base) ? .black.opacity(0.78) : .white.opacity(0.92)
        let color = Color(uiColor: base)

        ZStack {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.78), color, color.opacity(0.86)], startPoint: .leading, endPoint: .trailing))
            VStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.18)).frame(height: 2).padding(.top, 8)
                Spacer()
                Rectangle().fill(.white.opacity(0.18)).frame(height: 2).padding(.bottom, 8)
            }
            if w >= 14 {
                (Text(item.title).fontWeight(.semibold)
                    + Text(item.creator.isEmpty ? "" : "   \(item.creator)").fontWeight(.regular).foregroundColor(ink.opacity(0.7)))
                    .font(.system(size: min(13, max(10, w * 0.52))))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .frame(width: h - 36, height: w, alignment: .leading)
                    .rotationEffect(.degrees(90))
                    .frame(width: w, height: h - 36)
            }
        }
        .frame(width: w, height: h)
        .shadow(color: .black.opacity(0.25), radius: 2, x: 1, y: 0)
    }
}

/// Regal mit Buchrücken. Tippen öffnet den Artikel.
struct IOSSpineShelf: View {
    let items: [Item]
    var onDelete: (Item) -> Void
    private let spacing: CGFloat = 2
    private let padding: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let rows = rows(width: geo.size.width - padding * 2)
            ScrollView {
                LazyVStack(spacing: 26) {
                    ForEach(rows.indices, id: \.self) { r in
                        VStack(spacing: 0) {
                            HStack(alignment: .bottom, spacing: spacing) {
                                ForEach(rows[r]) { item in
                                    NavigationLink(value: item) { IOSSpineView(item: item) }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            Button("Löschen", systemImage: "trash", role: .destructive) { onDelete(item) }
                                        }
                                        .accessibilityLabel([item.title, item.creator].filter { !$0.isEmpty }.joined(separator: ", "))
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(height: 200, alignment: .bottom)
                            VStack(spacing: 0) {
                                Rectangle().fill(.quaternary).frame(height: 6)
                                LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
                            }
                        }
                    }
                }
                .padding(padding)
            }
        }
    }

    private func rows(width: CGFloat) -> [[Item]] {
        var result: [[Item]] = [], current: [Item] = []
        var used: CGFloat = 0
        for item in items {
            let w = IOSSpineStyle.width(item) + spacing
            if used + w > width, !current.isEmpty { result.append(current); current = []; used = 0 }
            current.append(item)
            used += w
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
