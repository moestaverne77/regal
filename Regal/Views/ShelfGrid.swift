import SwiftData
import SwiftUI

struct ShelfGrid: View {
    let items: [Item]
    @Binding var selection: PersistentIdentifier?
    var onOpen: () -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: (Item) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 24, alignment: .top)],
                      spacing: 28) {
                ForEach(items) { item in
                    ShelfCell(item: item, isSelected: selection == item.id)
                        .onTapGesture(count: 2) { selection = item.id; onOpen() }
                        .onTapGesture { selection = item.id }
                        .draggable(ItemDrag.payload(item)) { CoverView(item: item).frame(width: 70) }
                        .contextMenu {
                            if item.activeLoan == nil {
                                Button("Verleihen …", systemImage: "person.crop.circle.badge.plus") { onLend(item) }
                            } else {
                                Button("Als zurückgegeben markieren", systemImage: "arrow.uturn.backward") {
                                    item.activeLoan?.markReturned()
                                }
                            }
                            Button("Cover suchen …", systemImage: "photo.badge.magnifyingglass") { onFindCover(item) }
                            Button("Wert aktualisieren", systemImage: "eurosign.circle") {
                                Task { _ = await item.refreshValue() }
                            }
                            Divider()
                            Button("Entfernen …", systemImage: "trash", role: .destructive) { onDelete(item) }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(selection == item.id ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(24)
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
