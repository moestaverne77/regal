import SwiftData
import SwiftUI

struct ItemTable: View {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onOpenBook: (Item, CGFloat) -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void

    /// Preisspalten der Ankaufs- und Verkaufsdienste, einzeln ein- und ausblendbar (gespeichert).
    @AppStorage("tablePriceColumns") private var priceColumnsRaw = ""
    @State private var fetching = false
    @State private var fetchProgress = ""
    @State private var fetchTask: Task<Void, Never>?

    struct PriceColumn: Identifiable, Hashable {
        let id: String            // Name des Dienstes bzw. "best"
        var label: String { id == "best" ? String(localized: "Bester Ankauf") : id }
        func price(_ item: Item) -> Double? {
            id == "best" ? item.bestBuyback?.price : item.priceOffers.first { $0.name == id }?.price
        }
        static let all: [PriceColumn] = ["best", "momox", "rebuy", "medimops", "Booklooker", "ZVAB"].map { PriceColumn(id: $0) }
    }
    private var visiblePriceColumns: [PriceColumn] {
        let chosen = Set(priceColumnsRaw.split(separator: ",").map(String.init))
        return PriceColumn.all.filter { chosen.contains($0.id) }
    }
    private func setPriceColumn(_ col: PriceColumn, _ on: Bool) {
        var chosen = Set(priceColumnsRaw.split(separator: ",").map(String.init))
        if on { chosen.insert(col.id) } else { chosen.remove(col.id) }
        priceColumnsRaw = chosen.sorted().joined(separator: ",")
    }

    @State private var sortOrder: [KeyPathComparator<Item>] = []
    @State private var filters: [Column: String] = [:]
    /// Gemessene Lage der Spalten (Fensterkoordinaten), damit die Filterfelder exakt darüber sitzen.
    @State private var columnFrames: [Column: CGRect] = [:]
    @State private var filterOriginX: CGFloat = 0

    /// Spalten, in denen gesucht werden kann.
    enum Column: String, CaseIterable, Identifiable {
        case title = "Titel", kind = "Typ", creator = "Autor / Interpret", genre = "Genre"
        case year = "Jahr", value = "Wert", status = "Status"
        var id: String { rawValue }
        var label: String { String(localized: String.LocalizationValue(rawValue)) }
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
            priceBar
            filterRow
            Divider()
            table
        }
    }

    // MARK: Preise

    private var priceBar: some View {
        HStack(spacing: 10) {
            if fetching {
                ProgressView().controlSize(.small)
                Text(fetchProgress).font(.caption).foregroundStyle(.secondary)
                Button("Abbrechen") { fetchTask?.cancel() }.controlSize(.small)
            }
            Spacer()
            Menu {
                ForEach(PriceColumn.all) { col in
                    Toggle(col.label, isOn: Binding(get: { visiblePriceColumns.contains(col) }, set: { setPriceColumn(col, $0) }))
                }
            } label: { Label("Preisspalten", systemImage: "tablecells.badge.ellipsis") }
                .fixedSize()
            Menu {
                Button("Preise der Auswahl abrufen") { fetch(selectedItems) }.disabled(selectedItems.isEmpty)
                Button("Fehlende oder alte Preise aller angezeigten Artikel abrufen") { fetch(OfferFetcher.stale(shown)) }
                Button("Preise aller angezeigten Artikel neu abrufen") { fetch(shown.filter { !$0.barcode.isEmpty }) }
            } label: { Label("Preise abrufen", systemImage: "arrow.triangle.2.circlepath") }
                .fixedSize().disabled(fetching)
        }
        .padding(.horizontal, 8).padding(.top, 4)
    }

    /// Ruft die Preise nacheinander ab (mit Pausen, um die Seiten nicht zu belasten); lässt sich abbrechen.
    private func fetch(_ todo: [Item]) {
        guard !todo.isEmpty, !fetching else { return }
        fetching = true
        fetchTask = Task { @MainActor in
            for (n, item) in todo.enumerated() {
                if Task.isCancelled { break }
                fetchProgress = "\(n + 1)/\(todo.count) · \(item.title)"
                await OfferFetcher.fetch(item)
            }
            fetching = false; fetchProgress = ""
        }
    }

    // MARK: Spaltensuche

    private var filterRow: some View {
        let measured = Column.allCases.allSatisfy { columnFrames[$0] != nil }
        return Group {
            if measured {
                ZStack(alignment: .topLeading) {
                    ForEach(Column.allCases) { col in
                        let f = fieldFrame(col)
                        filterField(col).frame(width: f.width).offset(x: f.minX)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            } else {
                HStack(spacing: 0) { ForEach(Column.allCases) { filterField($0) } }
            }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .trailing) {
            if filters.values.contains(where: { !$0.isEmpty }) {
                Button("Alle löschen") { filters = [:] }.buttonStyle(.link).font(.callout)
                    .padding(.horizontal, 8).background(.bar)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { filterOriginX = $0 }
    }

    /// Von der linken Kante dieser Spalte bis zur linken Kante der nächsten (die Zellen haben links/rechts Innenabstand).
    private func fieldFrame(_ col: Column) -> (minX: CGFloat, width: CGFloat) {
        let all = Column.allCases
        guard let f = columnFrames[col], let i = all.firstIndex(of: col) else { return (0, 80) }
        let inset: CGFloat = 6
        let x = f.minX - filterOriginX - inset
        if i + 1 < all.count, let next = columnFrames[all[i + 1]] {
            return (x, max(40, next.minX - f.minX))
        }
        return (x, max(40, f.width + inset * 2))
    }

    private func filterField(_ col: Column) -> some View {
        let text = Binding(get: { filters[col] ?? "" }, set: { filters[col] = $0 })
        let active = !text.wrappedValue.isEmpty
        return HStack(spacing: 2) {
            TextField(col.label, text: text).textFieldStyle(.plain).font(.callout)
            if active {
                Button { filters[col] = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .help("Filter in „\(col.label)“ löschen")
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(.quaternary.opacity(active ? 1 : 0.5), in: .rect(cornerRadius: 6))
        .overlay { if active { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(0.7)) } }
        .padding(.horizontal, 2)
    }

    /// Meldet Lage und Breite einer Spalte anhand ihrer Zellen (bei jeder Größenänderung).
    private func measured<V: View>(_ col: Column, _ content: V) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { f in
                if let old = columnFrames[col], abs(old.minX - f.minX) < 0.5, abs(old.width - f.width) < 0.5 { return }
                columnFrames[col] = f
            }
    }

    private var table: some View {
        Table(of: Item.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Titel", value: \.title) { item in
                measured(.title, HStack(spacing: 8) {
                    CoverView(item: item).frame(height: 28)
                    Text(item.title).lineLimit(1)
                })
            }
            TableColumn("Typ", value: \.kindLabel) { measured(.kind, Text($0.kind.singular)) }
                .width(min: 50, ideal: 70, max: 200)
            TableColumn("Autor / Interpret", value: \.creator) { measured(.creator, Text($0.creator).foregroundStyle(.secondary)) }
            TableColumn("Genre", value: \.genre) { measured(.genre, Text($0.genre).foregroundStyle(.secondary)) }
            TableColumn("Jahr", value: \.sortYear) { item in
                measured(.year, Text(item.year.map(String.init) ?? "–").foregroundStyle(.secondary))
            }.width(min: 40, ideal: 60, max: 200)
            TableColumn("Wert", value: \.sortValue) { item in
                measured(.value, Text(item.valueMedian?.formatted(.currency(code: "EUR")) ?? "–").monospacedDigit())
            }.width(min: 50, ideal: 90, max: 250)
            TableColumn("Status", value: \.statusLabel) { item in
                measured(.status, Group {
                    if let loan = item.activeLoan {
                        Text(loan.isOverdue ? String(localized: "überfällig · \(loan.contactName)") : loan.contactName)
                            .foregroundStyle(loan.isOverdue ? .red : .orange)
                    } else { Text("") }
                })
            }
            TableColumnForEach(visiblePriceColumns) { col in
                TableColumn(col.label) { item in
                    Text(col.price(item)?.formatted(.currency(code: "EUR")) ?? "–").monospacedDigit()
                        .foregroundStyle(col.id == "best" ? Color.green : Color.secondary)
                }
                .width(min: 60, ideal: 80, max: 140)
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
