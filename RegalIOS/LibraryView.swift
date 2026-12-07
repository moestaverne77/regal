import SwiftData
import SwiftUI

enum LibraryMode { case owned, wishlist }

struct LibraryView: View {
    let mode: LibraryMode
    @Environment(\.modelContext) private var context
    @Query private var items: [Item]
    @State private var search = ""
    @State private var kind: MediaKind?
    @AppStorage("iosSort") private var sortRaw = SortKey.addedAt.rawValue
    @AppStorage("iosGrid") private var grid = true
    @State private var showAdd = false
    @State private var addStart: AddItemView.Start = .search

    private var sortKey: SortKey { SortKey(rawValue: sortRaw) ?? .addedAt }

    private var visible: [Item] {
        items
            .filter { mode == .wishlist ? $0.isWishlist : (!$0.isWishlist && !$0.isSold) }
            .filter { kind == nil || $0.kind == kind }
            .filter { search.isEmpty || $0.matches(search) }
            .sorted(by: sortKey.areInIncreasingOrder)
    }

    private var title: String { mode == .wishlist ? String(localized: "Wunschliste") : String(localized: "Regal") }

    private var subtitle: String {
        let list = visible
        let total = list.compactMap(\.valueMedian).reduce(0, +)
        let count = String(localized: "\(list.count) Artikel")
        return total > 0 ? "\(count) · ca. \(total.formatted(.currency(code: "EUR").precision(.fractionLength(0))))" : count
    }

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty || visible.isEmpty { emptyState } else if grid { gridView } else { listView }
            }
            .navigationTitle(title)
            .syncStatusBar(show: true, itemCount: items.count)
            .navigationDestination(for: Item.self) { ItemDetailView(item: $0) }
            .searchable(text: $search, prompt: Text("Regal durchsuchen"))
            .toolbar { toolbar }
            .sheet(isPresented: $showAdd) {
                AddItemView(start: addStart, wishlist: mode == .wishlist)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Typ", selection: $kind) {
                    Text("Alle Typen").tag(MediaKind?.none)
                    ForEach(MediaKind.allCases) { Text($0.title).tag(MediaKind?.some($0)) }
                }
                Picker("Sortierung", selection: $sortRaw) {
                    ForEach(SortKey.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle(isOn: $grid) { Label("Als Raster anzeigen", systemImage: "square.grid.2x2") }
            } label: {
                Image(systemName: kind == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if BarcodeScannerView.isAvailable {
                    Button("Strichcode scannen", systemImage: "barcode.viewfinder") { addStart = .scan; showAdd = true }
                }
                Button("Titel suchen", systemImage: "magnifyingglass") { addStart = .search; showAdd = true }
                Button("Von Hand eintragen", systemImage: "square.and.pencil") { addStart = .manual; showAdd = true }
            } label: {
                Image(systemName: "plus")
            }
        }
    }

    private var gridView: some View {
        ScrollView {
            Text(subtitle).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 14)], spacing: 18) {
                ForEach(visible) { item in
                    NavigationLink(value: item) {
                        VStack(spacing: 4) {
                            ItemCoverView(item: item)
                                .frame(height: 150, alignment: .bottom)
                            Text(item.title).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                            if !item.creator.isEmpty {
                                Text(item.creator).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu { contextActions(item) }
                }
            }
            .padding()
        }
    }

    private var listView: some View {
        List {
            Section(footer: Text(subtitle)) {
            ForEach(visible) { item in
                NavigationLink(value: item) {
                    HStack(spacing: 12) {
                        ItemCoverView(item: item, maxPixel: 160)
                            .frame(width: 44, height: 60)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).lineLimit(2)
                            Text([item.creator, item.kind.singular].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if let v = item.valueMedian {
                            Text(v.formatted(.currency(code: "EUR"))).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions { Button("Löschen", role: .destructive) { context.delete(item) } }
            }
            }
        }
    }

    @ViewBuilder
    private func contextActions(_ item: Item) -> some View {
        Button(item.isWishlist ? String(localized: "Ins Regal stellen") : String(localized: "Auf die Wunschliste"), systemImage: item.isWishlist ? "books.vertical" : "heart") {
            item.isWishlist.toggle()
        }
        Button("Löschen", systemImage: "trash", role: .destructive) { context.delete(item) }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(items.isEmpty ? String(localized: "Noch nichts im Regal") : String(localized: "Keine Treffer"), systemImage: "books.vertical")
        } description: {
            Text(items.isEmpty
                 ? String(localized: "Tippe auf +, um einen Strichcode zu scannen oder nach einem Titel zu suchen. Mit iCloud erscheinen hier auch die Artikel von deinem Mac.")
                 : String(localized: "Ändere Suche oder Filter."))
        }
    }
}
