import AppKit
import SwiftData
import SwiftUI

/// Maße und Farbe eines Buchrückens, stabil pro Artikel.
private enum SpineStyle {
    private static let colors = NSCache<NSString, NSColor>()

    static func stableNumber(_ uid: String) -> Int {
        uid.utf8.reduce(7) { ($0 &* 31) &+ Int($1) } & 0x7fffffff
    }

    static func width(_ item: Item) -> CGFloat {
        switch item.kind {
        case .book: min(48, max(18, CGFloat(item.pageCount ?? 280) / 11))
        case .lp: 9
        case .cd: 15
        case .dvd, .game: 17
        case .bluray: 16
        case .other: 38
        }
    }

    static func height(_ item: Item) -> CGFloat {
        let variation = CGFloat(stableNumber(item.uid) % 28)
        switch item.kind {
        case .book: return 150 + variation
        case .lp: return 190
        case .cd: return 118
        case .dvd: return 172
        case .bluray: return 160
        case .game: return 168
        case .other: return 120 + variation
        }
    }

    static func color(_ item: Item) -> NSColor {
        let key = "\(item.uid)-\(item.coverData?.count ?? 0)" as NSString
        if let hit = colors.object(forKey: key) { return hit }
        let c: NSColor
        if let data = item.coverData {
            let avg = BookModel.averageColor(data)
            c = avg.blended(withFraction: 0.12, of: .black) ?? avg
        } else {
            c = NSColor(hue: CGFloat(stableNumber(item.uid) % 360) / 360, saturation: 0.42, brightness: 0.62, alpha: 1)
        }
        colors.setObject(c, forKey: key)
        return c
    }
}

private struct SpineView: View {
    let item: Item
    let isSelected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let w = SpineStyle.width(item), h = SpineStyle.height(item)
        let base = SpineStyle.color(item)
        let color = Color(nsColor: base)
        let light = (base.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0.5) > 0.62
        let ink: Color = light ? .black.opacity(0.78) : .white.opacity(0.92)

        ZStack {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.78), color, color.opacity(0.86)],
                                     startPoint: .leading, endPoint: .trailing))       // leicht gewölbter Rücken
            VStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.18)).frame(height: 2).padding(.top, 8)
                Spacer()
                Rectangle().fill(.white.opacity(0.18)).frame(height: 2).padding(.bottom, 8)
            }
            if w >= 14 {
                (Text(item.title).fontWeight(.semibold)
                    + Text(item.creator.isEmpty ? "" : "   \(item.creator)").fontWeight(.regular).foregroundColor(ink.opacity(0.7)))
                    .font(.system(size: min(13, w * 0.52)))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .frame(width: h - 36, height: w, alignment: .leading)
                    .rotationEffect(.degrees(90))
                    .frame(width: w, height: h - 36)
            }
        }
        .frame(width: w, height: h)
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2.5)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 2, x: 1, y: 0)
        .offset(y: hovering ? -8 : 0)
        .animation(reduceMotion ? nil : .smooth(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .help("\(item.title)\(item.creator.isEmpty ? "" : " – \(item.creator)")")
    }
}

private struct ShelfBoard: View {
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(.quaternary).frame(height: 6)
            LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
        }
    }
}

/// Bücherregal mit Buchrücken. Ein Klick zieht das Buch heraus und zeigt es groß (3D, drehbar).
struct SpineShelfView: View {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onOpen: () -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void

    private struct Opened: Identifiable { let item: Item; let startX: CGFloat; var id: String { item.uid } }
    @State private var opened: Opened?
    @State private var closing = false
    @State private var anchor: PersistentIdentifier?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selectedItems: [Item] { items.filter { selection.contains($0.id) } }
    private let spacing: CGFloat = 2
    private let padding: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ScrollView {
                    LazyVStack(spacing: 26) {
                        ForEach(rows(width: geo.size.width - padding * 2).indices, id: \.self) { r in
                            let row = rows(width: geo.size.width - padding * 2)[r]
                            VStack(spacing: 0) {
                                HStack(alignment: .bottom, spacing: spacing) {
                                    ForEach(row) { item in spine(item, containerWidth: geo.size.width) }
                                    Spacer(minLength: 0)
                                }
                                .frame(height: 200, alignment: .bottom)
                                ShelfBoard()
                            }
                        }
                    }
                    .padding(padding)
                    .coordinateSpace(name: "shelf")
                }
                .contentShape(Rectangle())
                .onTapGesture { selection = [] }

                if let opened { viewer(opened, containerWidth: geo.size.width) }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.escape) {
            if opened != nil { closing = true } else { selection = [] }
            return .handled
        }
        .onDeleteCommand { if !selectedItems.isEmpty { onDelete(selectedItems) } }
        .onCommand(#selector(NSResponder.selectAll(_:))) { selection = Set(items.map(\.id)) }
    }

    // MARK: Regal

    private func rows(width: CGFloat) -> [[Item]] {
        var result: [[Item]] = [], current: [Item] = []
        var used: CGFloat = 0
        for item in items {
            let w = SpineStyle.width(item) + spacing
            if used + w > width, !current.isEmpty { result.append(current); current = []; used = 0 }
            current.append(item)
            used += w
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private func spine(_ item: Item, containerWidth: CGFloat) -> some View {
        SpineView(item: item, isSelected: selection.contains(item.id))
            .gesture(SpatialTapGesture(coordinateSpace: .named("shelf")).onEnded { value in
                tapped(item, atX: value.location.x, containerWidth: containerWidth)
            })
            .draggable(ItemDrag.payload(item, among: selectedItems)) { CoverView(item: item).frame(width: 70) }
            .contextMenu {
                ItemContextMenu(targets: selection.contains(item.id) ? selectedItems : [item],
                                onLend: onLend, onFindCover: onFindCover, onDelete: onDelete)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([item.title, item.creator].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint("Zieht das Buch aus dem Regal")
            .accessibilityAddTraits(selection.contains(item.id) ? [.isButton, .isSelected] : .isButton)
    }

    /// ⌘-Klick und ⇧-Klick wählen mehrere Artikel aus, ein normaler Klick zieht das Buch heraus.
    private func tapped(_ item: Item, atX x: CGFloat, containerWidth: CGFloat) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id); anchor = item.id }
        } else if flags.contains(.shift), let a = anchor,
                  let i = items.firstIndex(where: { $0.id == a }), let j = items.firstIndex(where: { $0.id == item.id }) {
            selection = Set(items[min(i, j)...max(i, j)].map(\.id))
        } else {
            selection = [item.id]; anchor = item.id
            let normalized = max(-1, min(1, (x / max(containerWidth, 1) - 0.5) * 2))
            closing = false
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { opened = Opened(item: item, startX: normalized) }
        }
    }

    // MARK: Große Ansicht

    private func viewer(_ o: Opened, containerWidth: CGFloat) -> some View {
        ZStack {
            Color.black.opacity(0.42)                                    // Abdunkelung, damit das Buch im Mittelpunkt steht
                .onTapGesture { closing = true }
            VStack(spacing: 14) {
                BookSceneView(kind: o.item.kind, cover: o.item.coverData, title: o.item.title, creator: o.item.creator, startX: o.startX,
                              closing: closing, animated: !reduceMotion) {
                    withAnimation(reduceMotion ? nil : .easeIn(duration: 0.15)) { opened = nil }
                    closing = false
                }
                .frame(maxWidth: 620, maxHeight: .infinity)
                .accessibilityLabel("\(o.item.title), große Ansicht")
                caption(o.item)
            }
            .padding(24)
        }
        .transition(.opacity)
    }

    @ViewBuilder private func caption(_ item: Item) -> some View {
        let content = HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.headline).lineLimit(1)
                if !item.creator.isEmpty { Text(item.creator).font(.caption).foregroundStyle(.secondary) }
            }
            Button("Informationen", systemImage: "info.circle") { closing = true; onOpen() }
            Button("Zurückstellen", systemImage: "arrow.uturn.backward") { closing = true }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.regularMaterial, in: .capsule)
        }
    }
}
