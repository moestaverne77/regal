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
    @State private var anchor: PersistentIdentifier?

    private var selectedItems: [Item] { items.filter { selection.contains($0.id) } }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 24, alignment: .top)],
                      spacing: 28) {
                ForEach(items) { item in
                    ShelfCell(item: item, isSelected: selection.contains(item.id))
                        .onTapGesture(count: 2) { selection = [item.id]; anchor = item.id; onOpen() }
                        .onTapGesture { select(item) }
                        .draggable(ItemDrag.payload(item, among: selectedItems)) { CoverView(item: item).frame(width: 70) }
                        .contextMenu {
                            ItemContextMenu(targets: selection.contains(item.id) ? selectedItems : [item],
                                            onLend: onLend, onFindCover: onFindCover, onDelete: onDelete)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(selection.contains(item.id) ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(24)
        }
        .contentShape(Rectangle())
        .onTapGesture { selection = [] }                       // Klick ins Leere hebt die Auswahl auf
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.escape) { selection = []; return .handled }
        .onDeleteCommand { if !selectedItems.isEmpty { onDelete(selectedItems) } }
        .onCommand(#selector(NSResponder.selectAll(_:))) { selection = Set(items.map(\.id)) }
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
