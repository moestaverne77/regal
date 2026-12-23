import AppKit
import SwiftData
import SwiftUI

struct ShelfGrid: View {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onOpenBook: (Item, CGFloat) -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void
    /// 3D-Regal: echte 3D-Körper auf Regalböden. Standard ist das flache Raster.
    var perspective = false
    var scrollRequest: ScrollRequest?
    /// Gesetzt nur in der Sortierung „Eigene Reihenfolge“: gezogene Artikel werden auf dem Ziel einsortiert.
    var reorder: ReorderCoordinator?
    @State private var anchor: PersistentIdentifier?
    @State private var localScroll: ScrollRequest?
    @FocusState private var focused: Bool
    @State private var flight = DragFlight()

    @AppStorage(ShelfZoom.key) private var zoom = 1.0
    private var cellWidth: CGFloat { 150 * zoom }
    private let spacing: CGFloat = 18
    private var selectedItems: [Item] { items.filter { selection.contains($0.id) } }

    var body: some View {
        GeometryReader { geo in
            Group {
                if perspective { shelfRows(width: geo.size.width) } else { flatGrid(width: geo.size.width) }
            }
            .contentShape(Rectangle())
            .onTapGesture { selection = [] }                       // Klick ins Leere hebt die Auswahl auf
            .rubberBandSelection(items, selection: $selection, flight: flight) { focused = true }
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
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                move(press, width: geo.size.width)
            }
            .onDeleteCommand { if !selectedItems.isEmpty { onDelete(selectedItems) } }
            .pinchZoom()
            .onCommand(#selector(NSResponder.selectAll(_:))) { selection = Set(items.map(\.id)) }
        }
    }

    // MARK: Flaches Raster

    private func flatGrid(width: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130 * zoom, maximum: 180 * zoom), spacing: 24, alignment: .top)],
                          spacing: 28) {
                    ForEach(items) { item in cell(item, tilt: 0, width: width).id(item.uid) }
                }
                .padding(24)
                .coordinateSpace(name: "shelfContent")
            }
            .onChange(of: scrollRequest) { _, r in
                guard let r else { return }
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(r.uid, anchor: .center) }
            }
            .onChange(of: localScroll) { _, r in
                guard let r else { return }
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(r.uid, anchor: .center) }
            }
        }
    }

    // MARK: 3D-Regal – Reihen werden automatisch angelegt, es gibt keine Obergrenze

    private func shelfRows(width: CGFloat) -> some View {
        let perRow = max(1, Int((width - 48 + spacing) / (cellWidth + spacing)))
        let rows = stride(from: 0, to: items.count, by: perRow).map { Array(items[$0..<min($0 + perRow, items.count)]) }
        return ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: 30) {
                ForEach(rows.indices, id: \.self) { r in
                    VStack(spacing: 0) {
                        HStack(alignment: .bottom, spacing: spacing) {
                            ForEach(rows[r].indices, id: \.self) { i in
                                cell(rows[r][i], tilt: tilt(i, of: rows[r].count), width: width).frame(width: cellWidth)
                            }
                            Spacer(minLength: 0)
                        }
                        shelfBoard
                    }
                    .id("row\(r)")
                }
            }
            .padding(24)
            .coordinateSpace(name: "shelfContent")
        }
        .onChange(of: scrollRequest) { _, r in
            guard let r, let i = items.firstIndex(where: { $0.uid == r.uid }) else { return }
            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo("row\(i / perRow)", anchor: .center) }
        }
        .onChange(of: localScroll) { _, r in
            guard let r, let i = items.firstIndex(where: { $0.uid == r.uid }) else { return }
            withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo("row\(i / perRow)", anchor: .center) }
        }
        }
    }

    /// Der Regalboden: eine schlichte Kante mit weichem Schattenverlauf, keine Holztextur.
    private var shelfBoard: some View {
        VStack(spacing: 0) {
            Rectangle().fill(.quaternary).frame(height: 5)
            LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
        }
    }

    /// Körper am linken Rand schauen leicht nach rechts, am rechten nach links.
    private func tilt(_ index: Int, of count: Int) -> Double {
        guard count > 1 else { return 0 }
        let t = (Double(index) - Double(count - 1) / 2) / (Double(count) / 2)
        return -t * 22
    }

    // MARK: Pfeiltasten

    private func perRow(width: CGFloat) -> Int {
        perspective ? max(1, Int((width - 48 + spacing) / (cellWidth + spacing)))
                    : max(1, Int((width - 48 + 24) / (130 * zoom + 24)))
    }

    /// Pfeiltasten wählen den Nachbarn aus (⇧ erweitert die Auswahl).
    private func move(_ press: KeyPress, width: CGFloat) -> KeyPress.Result {
        guard !items.isEmpty else { return .ignored }
        let current = anchor.flatMap { a in items.firstIndex { $0.id == a } }
            ?? selectedItems.last.flatMap { s in items.firstIndex { $0.id == s.id } }
        let columns = perRow(width: width)
        var index = 0
        if let c = current {
            switch press.key {
            case .leftArrow: index = c - 1
            case .rightArrow: index = c + 1
            case .upArrow: index = c - columns
            default: index = c + columns
            }
            if index < 0 || index >= items.count { index = c }
        }
        let item = items[index]
        if press.modifiers.contains(.shift) { selection.insert(item.id) } else { selection = [item.id]; anchor = item.id }
        localScroll = ScrollRequest(uid: item.uid)
        return .handled
    }

    // MARK: Zelle und Auswahl

    private func cell(_ item: Item, tilt: Double, width: CGFloat) -> some View {
        ShelfCell(item: item, isSelected: selection.contains(item.id), tilt: tilt, perspective: perspective, size: cellWidth)
            .gesture(SpatialTapGesture(coordinateSpace: .named("shelfContent")).onEnded { value in
                tapped(item, atX: value.location.x, width: width)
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
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
            .help(item.title)
            .accessibilityElement(children: .combine)
            .accessibilityLabel([item.title, item.creator].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint("Öffnet die große Ansicht")
            .accessibilityAddTraits(selection.contains(item.id) ? [.isButton, .isSelected] : .isButton)
    }

    /// ⌘-Klick und ⇧-Klick wählen mehrere Artikel aus. Ein Klick markiert, ein zweiter Klick (oder die Leertaste) öffnet die große Buchansicht.
    private func tapped(_ item: Item, atX x: CGFloat, width: CGFloat) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id); anchor = item.id }
        } else if flags.contains(.shift), let a = anchor,
                  let i = items.firstIndex(where: { $0.id == a }), let j = items.firstIndex(where: { $0.id == item.id }) {
            selection = Set(items[min(i, j)...max(i, j)].map(\.id))
        } else if selection == [item.id] {
            // Zweiter Klick auf den markierten Artikel: große Ansicht.
            onOpenBook(item, max(-1, min(1, (x / max(width, 1) - 0.5) * 2)))
        } else {
            selection = [item.id]; anchor = item.id                // erster Klick markiert nur
        }
    }
}

private struct ShelfCell: View {
    let item: Item
    let isSelected: Bool
    var tilt: Double = 0
    var perspective = false
    var size: CGFloat = 130
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var rendered: NSImage?

    private var raised: Bool { perspective && (isSelected || hovering) }
    private var angle: Int { Int((tilt / 8).rounded()) * 8 }

    var body: some View {
        Group {
            if perspective { shelfObject } else { flatCell }
        }
        .onHover { hovering = $0 }
    }

    /// Echter 3D-Körper auf dem Regalboden.
    private var shelfObject: some View {
        ZStack(alignment: .bottom) {
            Ellipse()                                              // Kontaktschatten auf dem Boden
                .fill(.black.opacity(0.28))
                .frame(width: size * 0.6, height: 9)
                .blur(radius: 5)
                .offset(y: 3)
            Group {
                if let rendered {
                    Image(nsImage: rendered).resizable().scaledToFit()
                } else {
                    CoverView(item: item).frame(width: size * 0.6)      // Platzhalter, bis das 3D-Bild fertig ist
                }
            }
            .frame(width: size, height: size)
            .shadow(color: isSelected ? Color.accentColor : .clear, radius: isSelected ? 9 : 0)
            .scaleEffect(raised ? 1.05 : 1, anchor: .bottom)
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: raised)
        }
        .frame(width: size, height: size)
        .padding(.bottom, -size * 0.08)                           // Körper steht auf dem Boden
        .task(id: "\(item.uid)-\(item.coverData?.count ?? 0)-\(item.kindRaw)-\(item.title)-\(item.creator)-\(item.pageCount ?? 0)-\(angle)") {
            rendered = await ShelfRenderer.shared.image(kind: item.kind, cover: item.coverData, uid: item.uid,
                                                        title: item.title, creator: item.creator, pages: item.pageCount, angle: angle)
        }
    }

    private var flatCell: some View {
        VStack(spacing: 8) {
            CoverView(item: item)
                .frame(maxWidth: .infinity)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
            VStack(spacing: 2) {
                Text(item.title).font(.callout).lineLimit(2).multilineTextAlignment(.center)
                if !item.creator.isEmpty {
                    Text(item.creator).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if let loan = item.activeLoan {
                    Text("verliehen an \(loan.contactName)")
                        .font(.caption)
                        .foregroundStyle(loan.isOverdue ? .red : .orange)
                        .lineLimit(1)
                }
            }
        }
    }
}
