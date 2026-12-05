import SwiftData
import SwiftUI

struct ItemTable: View {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onOpenBook: (Item, CGFloat) -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void

    @State private var sortOrder: [KeyPathComparator<Item>] = []
    @State private var filters: [Column: String] = [:]

    /// Spalten, in denen gesucht werden kann.
    enum Column: String, CaseIterable, Identifiable {
        case title = "Titel", kind = "Typ", creator = "Autor / Interpret", genre = "Genre"
        case year = "Jahr", value = "Wert", status = "Status"
        var id: String { rawValue }
        func text(_ item: Item) -> String {
            switch self {
            case .title: item.title
            case .kind: item.kind.singular
            case .creator: item.creator
            case .genre: item.genre
            case .year: item.year.map(String.init) ?? ""
            case .value: item.valueMedian?.formatted(.currency(code: "EUR")) ?? ""
            case .status: item.activeLoan?.contactName ?? ""
            }
        }
    }

    /// Alle Spaltenfilter müssen zutreffen (UND); innerhalb einer Spalte genügt ein Treffer im Text.
    private var shown: [Item] {
        let active = filters.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        var list = items
        if !active.isEmpty {
            list = list.filter { item in
                active.allSatisfy { col, q in
                    col.text(item).localizedStandardContains(q.trimmingCharacters(in: .whitespaces))
                }
            }
        }
        return sortOrder.isEmpty ? list : list.sorted(using: sortOrder)
    }

    private var selectedItems: [Item] { items.filter { selection.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            filterRow
            Divider()
            table
        }
    }

    // MARK: Spaltensuche

    private var filterRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
            ForEach(Column.allCases) { col in
                HStack(spacing: 2) {
                    TextField(col.rawValue, text: Binding(get: { filters[col] ?? "" }, set: { filters[col] = $0 }))
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !(filters[col] ?? "").isEmpty {
                        Button { filters[col] = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Filter in „\(col.rawValue)“ löschen")
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.quaternary.opacity((filters[col] ?? "").isEmpty ? 0.5 : 1), in: .rect(cornerRadius: 6))
                .overlay {
                    if !(filters[col] ?? "").isEmpty {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(0.7))
                    }
                }
            }
            if filters.values.contains(where: { !$0.isEmpty }) {
                Button("Alle löschen") { filters = [:] }.buttonStyle(.link).font(.callout)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var table: some View {
        Table(of: Item.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Titel", value: \.title) { item in
                HStack(spacing: 8) {
                    CoverView(item: item).frame(height: 28)
                    Text(item.title).lineLimit(1)
                }
            }
            TableColumn("Typ", value: \.kindLabel) { Text($0.kind.singular) }.width(70)
            TableColumn("Autor / Interpret", value: \.creator) { Text($0.creator).foregroundStyle(.secondary) }
            TableColumn("Genre", value: \.genre) { Text($0.genre).foregroundStyle(.secondary) }
            TableColumn("Jahr", value: \.sortYear) { item in
                Text(item.year.map(String.init) ?? "–").foregroundStyle(.secondary)
            }.width(50)
            TableColumn("Wert", value: \.sortValue) { item in
                Text(item.valueMedian?.formatted(.currency(code: "EUR")) ?? "–").monospacedDigit()
            }.width(80)
            TableColumn("Status", value: \.statusLabel) { item in
                if let loan = item.activeLoan {
                    Text(loan.isOverdue ? "überfällig · \(loan.contactName)" : loan.contactName)
                        .foregroundStyle(loan.isOverdue ? .red : .orange)
                }
            }
        } rows: {
            ForEach(shown) { item in
                TableRow(item).draggable(ItemDrag.payload(item, among: selectedItems))
            }
        }
        .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
            let targets = shown.filter { ids.contains($0.id) }
            if !targets.isEmpty {
                ItemContextMenu(targets: targets, onLend: onLend, onFindCover: onFindCover, onDelete: onDelete)
            }
        } primaryAction: { ids in                              // Doppelklick auf eine Zeile
            if ids.count == 1, let item = shown.first(where: { ids.contains($0.id) }) { onOpenBook(item, 0) }
        }
    }
}

/// Sortierschlüssel für die Tabellenspalten (Optionale und berechnete Werte).
extension Item {
    var kindLabel: String { kind.singular }
    var sortYear: Int { year ?? 0 }
    var sortValue: Double { valueMedian ?? -1 }
    var statusLabel: String { activeLoan.map { ($0.isOverdue ? "0 " : "1 ") + $0.contactName } ?? "" }
}
