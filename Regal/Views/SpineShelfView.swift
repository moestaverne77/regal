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
        case .lp: 19            // breit genug, damit Titel und Interpret lesbar bleiben
        case .cd: 19
        case .dvd, .game: 21
        case .boardgame: 38
        case .card: 12
        case .lego: 38
        case .comic: 14
        case .bluray: 20
        case .other: 38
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
    var zoom: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let w = SpineStyle.width(item) * zoom, h = SpineStyle.height(item) * zoom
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
                Text("\(Text(item.title).fontWeight(.semibold))\(Text(item.creator.isEmpty ? "" : "   \(item.creator)").fontWeight(.regular).foregroundColor(ink.opacity(0.7)))")
                    .font(.system(size: min(13, max(10, w * 0.52))))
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
    var onOpenBook: (Item, CGFloat) -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void

    var scrollRequest: ScrollRequest?
    var reorder: ReorderCoordinator?
    @AppStorage(ShelfZoom.key) private var zoom = 1.0
    @State private var anchor: PersistentIdentifier?
    @State private var localScroll: ScrollRequest?
    @State private var shelfWidth: CGFloat = 900
    @FocusState private var focused: Bool
    @State private var flight = DragFlight()

    private var selectedItems: [Item] { items.filter { selection.contains($0.id) } }
    private let spacing: CGFloat = 2
    private let padding: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 26) {
                        ForEach(rows(width: geo.size.width - padding * 2).indices, id: \.self) { r in
                            let row = rows(width: geo.size.width - padding * 2)[r]
                            VStack(spacing: 0) {
                                HStack(alignment: .bottom, spacing: spacing) {
                                    ForEach(row) { item in spine(item, containerWidth: geo.size.width) }
                                    Spacer(minLength: 0)
                                }
                                .frame(height: 200 * zoom, alignment: .bottom)
                                ShelfBoard()
                            }
                            .id("row\(r)")
                        }
                    }
                    .padding(padding)
                    .coordinateSpace(name: "shelf")
                }
                .onChange(of: scrollRequest) { _, req in
                    guard let req else { return }
                    let all = rows(width: geo.size.width - padding * 2)
                    guard let r = all.firstIndex(where: { row in row.contains { $0.uid == req.uid } }) else { return }
                    withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo("row\(r)", anchor: .center) }
                }
                .onChange(of: localScroll) { _, req in
                    guard let req else { return }
                    let all = rows(width: geo.size.width - padding * 2)
                    guard let r = all.firstIndex(where: { row in row.contains { $0.uid == req.uid } }) else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo("row\(r)", anchor: .center) }
                }
                }
                .contentShape(Rectangle())
                .onTapGesture { selection = [] }
                .rubberBandSelection(items, selection: $selection, flight: flight) { focused = true }

            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shelfWidth = $0 }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.escape) { selection = []; return .handled }
        .onKeyPress(.space) {
            guard selection.count == 1, let item = selectedItems.first else { return .ignored }
            onOpenBook(item, 0)
            return .handled
        }
        .onKeyPress(.return) {
            guard selection.count == 1, let item = selectedItems.first else { return .ignored }
            onOpenBook(item, 0)
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in move(press) }
        .onDeleteCommand { if !selectedItems.isEmpty { onDelete(selectedItems) } }
        .pinchZoom()
        .onCommand(#selector(NSResponder.selectAll(_:))) { selection = Set(items.map(\.id)) }
    }

    // MARK: Pfeiltasten

    /// Links/rechts: Nachbar im Regal. Oben/unten: gleiche Stelle in der Reihe darüber bzw. darunter.
    private func move(_ press: KeyPress) -> KeyPress.Result {
        guard !items.isEmpty else { return .ignored }
        let all = rows(width: shelfWidth - padding * 2)
        let currentID = anchor ?? selectedItems.last?.id
        var r = 0, p = 0
        if let id = currentID, let found = all.enumerated().first(where: { $0.element.contains { $0.id == id } }) {
            r = found.offset; p = found.element.firstIndex { $0.id == id } ?? 0
            switch press.key {
            case .leftArrow: if p > 0 { p -= 1 } else if r > 0 { r -= 1; p = all[r].count - 1 }
            case .rightArrow: if p < all[r].count - 1 { p += 1 } else if r < all.count - 1 { r += 1; p = 0 }
            case .upArrow: if r > 0 { r -= 1; p = min(p, all[r].count - 1) }
            default: if r < all.count - 1 { r += 1; p = min(p, all[r].count - 1) }
            }
        }
        let item = all[r][p]
        if press.modifiers.contains(.shift) { selection.insert(item.id) } else { selection = [item.id]; anchor = item.id }
        localScroll = ScrollRequest(uid: item.uid)
        return .handled
    }

    // MARK: Regal

    private func rows(width: CGFloat) -> [[Item]] {
        var result: [[Item]] = [], current: [Item] = []
        var used: CGFloat = 0
        for item in items {
            let w = SpineStyle.width(item) * zoom + spacing
            if used + w > width, !current.isEmpty { result.append(current); current = []; used = 0 }
            current.append(item)
            used += w
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private func spine(_ item: Item, containerWidth: CGFloat) -> some View {
        SpineView(item: item, isSelected: selection.contains(item.id), zoom: zoom)
            .gesture(SpatialTapGesture(coordinateSpace: .named("shelf")).onEnded { value in
                tapped(item, atX: value.location.x, containerWidth: containerWidth)
            })
            .onDrag {
                let payload = ItemDrag.payload(item, among: selectedItems)
                let uids = ItemDrag.uids(from: [payload])
                reorder?.begin(uids)
                flight.begin(items.filter { uids.contains($0.uid) })
                return NSItemProvider(object: payload as NSString)
            } preview: { DragStack(item: item, selected: selectedItems) }
            .dropDestination(for: String.self) { payloads, _ in
                reorder?.drop(onto: item, payloads: payloads) ?? false
            } isTargeted: { reorder?.hover(item, targeted: $0) }
            .opacity(flight.uids.contains(item.uid) ? 0.25 : reorder.map { $0.order != nil && $0.dragging.contains(item.uid) } == true ? 0.4 : 1)
            .contextMenu {
                ItemContextMenu(targets: selection.contains(item.id) ? selectedItems : [item],
                                onLend: onLend, onFindCover: onFindCover, onDelete: onDelete)
            }
            .reportFrame(item.uid)
            .transition(.opacity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([item.title, item.creator].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint("Zieht das Buch aus dem Regal und öffnet die große Ansicht")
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
        } else if selection == [item.id] {
            let normalized = max(-1, min(1, (x / max(containerWidth, 1) - 0.5) * 2))
            onOpenBook(item, normalized)
        } else {
            selection = [item.id]; anchor = item.id                // erster Klick markiert nur
        }
    }
}
