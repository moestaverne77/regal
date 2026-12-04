import SwiftData
import SwiftUI

struct ItemTable: View {
    let items: [Item]
    @Binding var selection: PersistentIdentifier?
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: (Item) -> Void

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
                TableRow(item).draggable(ItemDrag.payload(item))
            }
        }
        .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
            if let item = items.first(where: { ids.contains($0.id) }) {
                if item.activeLoan == nil {
                    Button("Verleihen …") { onLend(item) }
                } else {
                    Button("Als zurückgegeben markieren") { item.activeLoan?.markReturned() }
                }
                Button("Cover suchen …") { onFindCover(item) }
                Button("Wert aktualisieren") { Task { _ = await item.refreshValue() } }
                Divider()
                Button("Entfernen …", role: .destructive) { onDelete(item) }
            }
        }
    }
}
