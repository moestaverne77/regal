import SwiftData
import SwiftUI

struct ItemTable: View {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onOpenBook: (Item, CGFloat) -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void

    private var selectedItems: [Item] { items.filter { selection.contains($0.id) } }

    var body: some View {
        Table(of: Item.self, selection: $selection) {
            TableColumn("Titel") { item in
                HStack(spacing: 8) {
                    CoverView(item: item).frame(height: 28)
                    Text(item.title).lineLimit(1)
                }
            }
            TableColumn("Typ") { Text($0.kind.singular) }.width(70)
            TableColumn("Autor / Interpret") { Text($0.creator).foregroundStyle(.secondary) }
            TableColumn("Genre") { Text($0.genre).foregroundStyle(.secondary) }
            TableColumn("Jahr") { item in
                Text(item.year.map(String.init) ?? "–").foregroundStyle(.secondary)
            }.width(50)
            TableColumn("Wert") { item in
                Text(item.valueMedian?.formatted(.currency(code: "EUR")) ?? "–").monospacedDigit()
            }.width(80)
            TableColumn("Status") { item in
                if let loan = item.activeLoan {
                    Text(loan.isOverdue ? "überfällig · \(loan.contactName)" : loan.contactName)
                        .foregroundStyle(loan.isOverdue ? .red : .orange)
                }
            }
        } rows: {
            ForEach(items) { item in
                TableRow(item).draggable(ItemDrag.payload(item, among: selectedItems))
            }
        }
        .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
            let targets = items.filter { ids.contains($0.id) }
            if !targets.isEmpty {
                ItemContextMenu(targets: targets, onLend: onLend, onFindCover: onFindCover, onDelete: onDelete)
            }
        } primaryAction: { ids in                              // Doppelklick auf eine Zeile
            if ids.count == 1, let item = items.first(where: { ids.contains($0.id) }) { onOpenBook(item, 0) }
        }
    }
}
