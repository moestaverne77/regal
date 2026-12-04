import AppKit
import SwiftData
import SwiftUI

struct ShelfGrid: View {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onOpen: () -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void
    /// 3D-Regal: schräg gestellte Cover auf Regalböden. Standard ist das flache Raster.
    var perspective = false
    @State private var anchor: PersistentIdentifier?

    private let cellWidth: CGFloat = 130
    private let spacing: CGFloat = 18
    private var selectedItems: [Item] { items.filter { selection.contains($0.id) } }

    var body: some View {
        Group {
            if perspective {
                GeometryReader { geo in shelfRows(width: geo.size.width) }
            } else {
                flatGrid
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { selection = [] }                       // Klick ins Leere hebt die Auswahl auf
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.escape) { selection = []; return .handled }
        .onDeleteCommand { if !selectedItems.isEmpty { onDelete(selectedItems) } }
        .onCommand(#selector(NSResponder.selectAll(_:))) { selection = Set(items.map(\.id)) }
    }

    // MARK: Flaches Raster

    private var flatGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 24, alignment: .top)],
                      spacing: 28) {
                ForEach(items) { item in cell(item, tilt: 0) }
            }
            .padding(24)
        }
    }

    // MARK: 3D-Regal – Reihen werden automatisch angelegt, es gibt keine Obergrenze

    private func shelfRows(width: CGFloat) -> some View {
        let perRow = max(1, Int((width - 48 + spacing) / (cellWidth + spacing)))
        let rows = stride(from: 0, to: items.count, by: perRow).map { Array(items[$0..<min($0 + perRow, items.count)]) }
        return ScrollView {
            LazyVStack(spacing: 30) {
                ForEach(rows.indices, id: \.self) { r in
                    VStack(spacing: 0) {
                        HStack(alignment: .bottom, spacing: spacing) {
                            ForEach(rows[r].indices, id: \.self) { i in
                                cell(rows[r][i], tilt: tilt(i, of: rows[r].count)).frame(width: cellWidth)
                            }
                            Spacer(minLength: 0)
                        }
                        shelfBoard
                    }
                }
            }
            .padding(24)
        }
    }

    /// Der Regalboden: eine schlichte Kante mit weichem Schattenverlauf, keine Holztextur.
    private var shelfBoard: some View {
        VStack(spacing: 0) {
            Rectangle().fill(.quaternary).frame(height: 5)
            LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
        }
    }

    /// Cover am linken Rand schauen leicht nach rechts, am rechten nach links.
    private func tilt(_ index: Int, of count: Int) -> Double {
        guard count > 1 else { return 0 }
        let t = (Double(index) - Double(count - 1) / 2) / (Double(count) / 2)
        return -t * 22
    }

    // MARK: Zelle und Auswahl

    private func cell(_ item: Item, tilt: Double) -> some View {
        ShelfCell(item: item, isSelected: selection.contains(item.id), tilt: tilt, perspective: perspective)
            .onTapGesture(count: 2) { selection = [item.id]; anchor = item.id; onOpen() }
            .onTapGesture { select(item) }
            .draggable(ItemDrag.payload(item, among: selectedItems)) { CoverView(item: item).frame(width: 70) }
            .contextMenu {
                ItemContextMenu(targets: selection.contains(item.id) ? selectedItems : [item],
                                onLend: onLend, onFindCover: onFindCover, onDelete: onDelete)
            }
            .help(item.title)
            .accessibilityElement(children: .combine)
            .accessibilityLabel([item.title, item.creator].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityAddTraits(selection.contains(item.id) ? [.isButton, .isSelected] : .isButton)
    }

    /// ⌘-Klick fügt hinzu oder entfernt, ⇧-Klick wählt einen Bereich, normaler Klick wählt einen Artikel.
    private func select(_ item: Item) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id); anchor = item.id }
        } else if flags.contains(.shift), let a = anchor,
                  let i = items.firstIndex(where: { $0.id == a }), let j = items.firstIndex(where: { $0.id == item.id }) {
            selection = Set(items[min(i, j)...max(i, j)].map(\.id))
        } else {
            selection = [item.id]; anchor = item.id
        }
    }
}

private struct ShelfCell: View {
    let item: Item
    let isSelected: Bool
    var tilt: Double = 0
    var perspective = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var raised: Bool { perspective && (isSelected || hovering) }

    var body: some View {
        VStack(spacing: 8) {
            CoverView(item: item)
                .frame(maxWidth: .infinity)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
                .shadow(color: .black.opacity(perspective ? 0.3 : 0), radius: perspective ? 6 : 0, y: perspective ? 6 : 0)
                .rotation3DEffect(.degrees(perspective && !raised ? tilt : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .scaleEffect(raised ? 1.06 : 1)
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: raised)
            if !perspective {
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
        .onHover { hovering = $0 }
    }
}
