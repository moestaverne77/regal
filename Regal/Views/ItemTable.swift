import AppKit
import SwiftData
import SwiftUI

struct ItemTable: View {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onOpenBook: (Item, CGFloat) -> Void
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void

    @AppStorage("fetchMetadataWithPrices") private var fetchMetadata = true
    @State private var fetching = false
    @State private var fetchProgress = ""
    @State private var fetchTask: Task<Void, Never>?
    /// Sichtbare Spalten (gespeichert, durch Komma getrennt; leer = Standardauswahl).
    @AppStorage("tableVisibleColumns") private var visibleRaw = ""

    @State private var sortOrder: [KeyPathComparator<Item>] = []
    @State private var filters: [Column: String] = [:]
    /// Gemessene Lage der Spalten (Fensterkoordinaten), damit die Filterfelder exakt darüber sitzen.
    @State private var columnFrames: [Column: CGRect] = [:]
    @State private var filterOriginX: CGFloat = 0

    /// Spalten, in denen gesucht werden kann.
    enum Column: String, CaseIterable, Identifiable {
        case title = "Titel", kind = "Typ", creator = "Autor / Interpret", genre = "Genre"
        case year = "Jahr", language = "Sprache", value = "Wert", status = "Status"
        case best = "Bester Ankauf", momox = "momox", rebuy = "rebuy", medimops = "medimops", booklooker = "Booklooker", zvab = "ZVAB"
        case discogs = "Discogs", discogsVG = "Discogs VG+"
        var id: String { rawValue }
        var label: String { String(localized: String.LocalizationValue(rawValue)) }
        /// Preisspalten der Ankaufs- und Marktdienste sind anfangs ausgeblendet.
        var hiddenByDefault: Bool { isDealer || self == .language }
        var isDealer: Bool { [.best, .momox, .rebuy, .medimops, .booklooker, .zvab, .discogs, .discogsVG].contains(self) }
        /// Zahlenspalten werden mit Vergleichen gefiltert (>2, <9, 2-9 …).
        var minWidth: CGFloat? { self == .title || self == .creator || self == .genre || self == .status ? nil : (self == .kind || self == .year ? 40 : 60) }
        var idealWidth: CGFloat? { self == .title ? nil : (self == .kind ? 70 : (self == .year ? 60 : (self == .value ? 90 : (isDealer ? 80 : nil)))) }
        var maxWidth: CGFloat? { self == .title || self == .creator || self == .genre || self == .status ? nil : 250 }
        var isNumeric: Bool { self == .year || self == .value || isDealer }
        func number(_ item: Item) -> Double? {
            switch self {
            case .year: item.year.map(Double.init)
            case .value: item.valueMedian
            case .best: item.bestBuyback?.price
            case .momox, .rebuy, .medimops, .booklooker, .zvab, .discogs, .discogsVG: item.priceOffers.first { $0.name == rawValue }?.price
            default: nil
            }
        }
        func text(_ item: Item) -> String {
            switch self {
            case .title: item.title
            case .kind: item.kind.singular
            case .creator: item.creator
            case .genre: item.genre
            case .language: Languages.name(item.language)
            case .status: item.activeLoan?.contactName ?? ""
            case .year: item.year.map(String.init) ?? ""
            default: number(item)?.formatted(.currency(code: "EUR")) ?? ""
            }
        }
    }

    private func isVisible(_ col: Column) -> Bool {
        visibleRaw.isEmpty ? !col.hiddenByDefault : visibleRaw.split(separator: ",").contains { $0 == col.id }
    }
    private func setVisible(_ col: Column, _ on: Bool) {
        var set = Set(visibleColumns.map(\.id))
        if on { set.insert(col.id) } else { set.remove(col.id) }
        guard !set.isEmpty else { return }                      // mindestens eine Spalte bleibt
        visibleRaw = Column.allCases.map(\.id).filter(set.contains).joined(separator: ",")
    }
    private var visibleColumns: [Column] { Column.allCases.filter(isVisible) }
    /// Sichtbare Spalten in der Reihenfolge, in der sie wirklich stehen (auch nach Verschieben per Ziehen).
    private var orderedVisible: [Column] {
        let cols = visibleColumns
        guard cols.allSatisfy({ columnFrames[$0] != nil }) else { return cols }
        return cols.sorted { columnFrames[$0]!.minX < columnFrames[$1]!.minX }
    }

    /// Alle Spaltenfilter müssen zutreffen (UND); innerhalb einer Spalte genügt ein Treffer im Text.
    private var shown: [Item] {
        let active = filters.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        var list = items
        if !active.isEmpty {
            list = list.filter { item in
                active.allSatisfy { col, q in
                    col.isNumeric ? NumberFilter(q).matches(col.number(item))
                                  : col.text(item).localizedStandardContains(q.trimmingCharacters(in: .whitespaces))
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
                ForEach(Column.allCases) { col in
                    Toggle(col.label, isOn: Binding(get: { isVisible(col) }, set: { setVisible(col, $0) }))
                }
                Divider()
                Button("Spalten zurücksetzen") { visibleRaw = "" }
            } label: { Label("Spalten", systemImage: "tablecells.badge.ellipsis") }
                .fixedSize()
            Menu {
                Button("Preise der Auswahl abrufen") { fetch(selectedItems) }.disabled(selectedItems.isEmpty)
                Button("Fehlende oder alte Preise aller angezeigten Artikel abrufen") { fetch(OfferFetcher.stale(shown)) }
                Button("Preise aller angezeigten Artikel neu abrufen") { fetch(shown.filter { !$0.barcode.isEmpty }) }
                Divider()
                Toggle("Dabei leere Felder ergänzen (Autor, Jahr, Seiten, Verlag …)", isOn: $fetchMetadata)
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
        let cols = orderedVisible
        let measured = cols.allSatisfy { columnFrames[$0] != nil }
        return Group {
            if measured {
                ZStack(alignment: .topLeading) {
                    ForEach(cols) { col in
                        let f = fieldFrame(col)
                        filterField(col).frame(width: f.width).offset(x: f.minX)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            } else {
                HStack(spacing: 0) { ForEach(cols) { filterField($0) } }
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
        let all = orderedVisible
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

    /// Sortierung je Spalte (alle vom gleichen Typ, damit sich die Spalten frei zusammenstellen lassen).
    private func comparator(_ col: Column) -> KeyPathComparator<Item> {
        switch col {
        case .title: KeyPathComparator(\Item.title)
        case .kind: KeyPathComparator(\Item.kindLabel)
        case .creator: KeyPathComparator(\Item.creator)
        case .genre: KeyPathComparator(\Item.genre)
        case .language: KeyPathComparator(\Item.languageLabel)
        case .year: KeyPathComparator(\Item.sortYear)
        case .value: KeyPathComparator(\Item.sortValue)
        case .status: KeyPathComparator(\Item.statusLabel)
        case .best: KeyPathComparator(\Item.sortBest)
        case .momox: KeyPathComparator(\Item.sortMomox)
        case .rebuy: KeyPathComparator(\Item.sortRebuy)
        case .medimops: KeyPathComparator(\Item.sortMedimops)
        case .booklooker: KeyPathComparator(\Item.sortBooklooker)
        case .zvab: KeyPathComparator(\Item.sortZvab)
        case .discogs: KeyPathComparator(\Item.sortDiscogs)
        case .discogsVG: KeyPathComparator(\Item.sortDiscogsVG)
        }
    }

    @ViewBuilder private func cell(_ col: Column, _ item: Item) -> some View {
        switch col {
        case .title:
            HStack(spacing: 8) { CoverView(item: item).frame(height: 28); Text(item.title).lineLimit(1) }
        case .kind: Text(item.kind.singular)
        case .creator: Text(item.creator).foregroundStyle(.secondary)
        case .genre: Text(item.genre).foregroundStyle(.secondary)
        case .language: Text(Languages.name(item.language)).foregroundStyle(.secondary)
        case .year: Text(item.year.map(String.init) ?? "–").foregroundStyle(.secondary)
        case .value: Text(item.valueMedian?.formatted(.currency(code: "EUR")) ?? "–").monospacedDigit()
        case .status:
            if let loan = item.activeLoan {
                Text(loan.isOverdue ? String(localized: "überfällig · \(loan.contactName)") : loan.contactName)
                    .foregroundStyle(loan.isOverdue ? .red : .orange)
            } else { Text("") }
        default:
            let offer = col == .best ? item.bestBuyback : item.priceOffers.first { $0.name == col.rawValue }
            Text(col.number(item)?.formatted(.currency(code: "EUR")) ?? "–").monospacedDigit()
                .foregroundStyle(col == .best ? Color.green : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .contextMenu {
                    if let o = offer, let url = URL(string: o.url) {
                        Button(String(localized: "Bei \(o.name) öffnen"), systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(url) }
                    }
                }
        }
    }

    private var table: some View {
        Table(of: Item.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumnForEach(visibleColumns) { col in
                TableColumn(col.label, sortUsing: comparator(col)) { item in
                    measured(col, cell(col, item))
                }
                .width(min: col.minWidth, ideal: col.idealWidth, max: col.maxWidth)
            }
        } rows: {
            ForEach(shown) { item in
                TableRow(item).draggable(ItemDrag.payload(item, among: selectedItems))
            }
        }
        .id(visibleColumns.map(\.id).joined(separator: ","))      // bei geänderter Spaltenauswahl neu aufbauen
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
    var languageLabel: String { Languages.name(language) }
    var sortYear: Int { year ?? 0 }
    var sortValue: Double { valueMedian ?? -1 }
    private func offer(_ name: String) -> Double { priceOffers.first { $0.name == name }?.price ?? -1 }
    var sortBest: Double { bestBuyback?.price ?? -1 }
    var sortMomox: Double { offer("momox") }
    var sortRebuy: Double { offer("rebuy") }
    var sortMedimops: Double { offer("medimops") }
    var sortBooklooker: Double { offer("Booklooker") }
    var sortZvab: Double { offer("ZVAB") }
    var sortDiscogs: Double { offer("Discogs") }
    var sortDiscogsVG: Double { offer("Discogs VG+") }
    var statusLabel: String { activeLoan.map { ($0.isOverdue ? "0 " : "1 ") + $0.contactName } ?? "" }
}

/// Filter für Zahlenspalten. Mehrere Bedingungen, durch Leerzeichen getrennt, müssen alle zutreffen:
/// `>2` größer als, `>=2` mindestens, `<9` kleiner als, `<=9` höchstens, `=5` genau, `2-9` oder `2..9` von–bis,
/// `leer` oder `-` ohne Wert, `*` mit irgendeinem Wert. Eine Zahl allein bedeutet genau diesen Wert.
struct NumberFilter {
    private enum Rule { case gt(Double), ge(Double), lt(Double), le(Double), eq(Double), range(Double, Double), empty, any }
    private var rules: [Rule] = []

    init(_ text: String) {
        func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "€", with: "")) }
        for raw in text.split(whereSeparator: { $0 == " " || $0 == ";" }).map(String.init) {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            if t == "-" || t == "–" || t.lowercased() == "leer" { rules.append(.empty); continue }
            if t == "*" || t.lowercased() == "mit" { rules.append(.any); continue }
            if t.hasPrefix(">="), let v = num(String(t.dropFirst(2))) { rules.append(.ge(v)) }
            else if t.hasPrefix("<="), let v = num(String(t.dropFirst(2))) { rules.append(.le(v)) }
            else if t.hasPrefix(">"), let v = num(String(t.dropFirst())) { rules.append(.gt(v)) }
            else if t.hasPrefix("<"), let v = num(String(t.dropFirst())) { rules.append(.lt(v)) }
            else if t.hasPrefix("="), let v = num(String(t.dropFirst())) { rules.append(.eq(v)) }
            else if let r = t.range(of: "..") ?? t.range(of: "-", range: t.index(after: t.startIndex)..<t.endIndex),
                    let a = num(String(t[..<r.lowerBound])), let b = num(String(t[r.upperBound...])) { rules.append(.range(min(a, b), max(a, b))) }
            else if let v = num(t) { rules.append(.eq(v)) }
        }
    }

    func matches(_ value: Double?) -> Bool {
        rules.allSatisfy { rule in
            switch rule {
            case .empty: return value == nil
            case .any: return value != nil
            default: break
            }
            guard let v = value else { return false }
            switch rule {
            case .gt(let x): return v > x
            case .ge(let x): return v >= x
            case .lt(let x): return v < x
            case .le(let x): return v <= x
            case .eq(let x): return abs(v - x) < 0.005
            case .range(let a, let b): return v >= a - 0.0001 && v <= b + 0.0001
            default: return true
            }
        }
    }
}
