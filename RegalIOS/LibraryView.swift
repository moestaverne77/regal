import SwiftData
import SwiftUI

/// Artikelliste einer Ansicht (Raster oder Liste) mit Suche, Typ-Filter und Sortierung.
struct LibraryView: View {
    let filter: IOSFilter
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @Query(filter: #Predicate<Item> { $0.trashedAt != nil }) private var trashed: [Item]
    @State private var confirmEmpty = false
    @Query(sort: \SmartShelf.createdAt) private var shelves: [SmartShelf]
    @State private var search = ""
    @State private var kind: MediaKind?
    @AppStorage("iosSort") private var sortRaw = SortKey.addedAt.rawValue
    @AppStorage("iosLayout") private var layoutRaw = "grid"
    @State private var soldItem: Item?
    @State private var showBatch = false
    @State private var listingItem: Item?
    @State private var selecting = false
    @State private var selected = Set<PersistentIdentifier>()
    @State private var showBulk = false
    @State private var addRequest: AddRequest?
    struct AddRequest: Identifiable { let id = UUID(); let start: AddItemView.Start }

    @AppStorage("macPromoHidden") private var welcomeHidden = false
    @AppStorage("guideHidden") private var guideHidden = false
    /// Der Willkommens-Eintrag steht ganz oben in „Alle Artikel“, solange er nicht entfernt wurde.
    private var showsGuide: Bool { filter == .all && search.isEmpty && !guideHidden && !selecting && kind == nil }
    private var showsWelcome: Bool { filter == .all && search.isEmpty && !welcomeHidden && !selecting && kind == nil }

    private var isSeries: Bool { if case .series = filter { return true } else { return false } }
    private var sortKey: SortKey { isSeries ? .series : (SortKey(rawValue: sortRaw) ?? .addedAt) }
    private var isWishlist: Bool { filter == .wishlist }

    private var visible: [Item] {
        filter.items(from: filter == .trash ? trashed : items, shelves: shelves)
            .filter { kind == nil || $0.kind == kind }
            .filter { search.isEmpty || $0.matches(search) }
            .sorted(by: sortKey.areInIncreasingOrder)
    }

    private var summary: String {
        let list = visible
        let total = list.compactMap(\.valueMedian).reduce(0, +)
        let count = String(localized: "\(list.count) Artikel")
        return total > 0 ? "\(count) · ca. \(total.formatted(.currency(code: "EUR").precision(.fractionLength(0))))" : count
    }

    private var seriesInfo: String? {
        guard case .series(let name) = filter else { return nil }
        let s = SeriesInfo.summary(of: name, in: items)
        guard s.highest > 0 else { return nil }
        var parts = [String(localized: "Vorhanden: \(SeriesInfo.ranges(s.owned))")]
        if !s.wished.isEmpty { parts.append(String(localized: "Gewünscht: \(SeriesInfo.ranges(s.wished))")) }
        if !s.missing.isEmpty { parts.append(String(localized: "Fehlt: \(SeriesInfo.ranges(s.missing))")) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Group {
            if visible.isEmpty && !showsWelcome && !showsGuide { emptyState }
            else if layoutRaw == "spines" { IOSSpineShelf(items: visible) { remove($0) } }
            else if layoutRaw == "grid" || layoutRaw == "3d" { gridView }
            else { listView }
        }
        .navigationTitle(filter.title(shelves: shelves))
        .navigationBarTitleDisplayMode(.inline)
        .syncStatusBar(show: true, itemCount: items.count)
        .searchable(text: $search, prompt: Text("Regal durchsuchen"))
        .toolbar { toolbar }
        .environment(\.editMode, .constant(selecting && layoutRaw == "list" ? .active : .inactive))
        .sheet(item: $addRequest) { req in AddItemView(start: req.start, wishlist: isWishlist, startKind: { if case .kind(let k) = filter { k } else { kind } }()) }
        .fullScreenCover(isPresented: $showBatch) { BatchScanView(wishlist: isWishlist) }
        .sheet(item: $soldItem) { IOSSoldSheet(item: $0) }
        .sheet(item: $listingItem) { IOSListingSheet(item: $0) }
        .confirmationDialog("Papierkorb endgültig leeren?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Papierkorb leeren", role: .destructive) { trashed.forEach { context.delete($0) } }
        } message: { Text("Das lässt sich nicht rückgängig machen.") }
        .sheet(isPresented: $showBulk) {
            IOSBulkSheet(items: visible.filter { selected.contains($0.id) }) { selected = []; selecting = false }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if filter == .trash && !selecting {
            ToolbarItem(placement: .primaryAction) {
                Menu("Papierkorb", systemImage: "ellipsis.circle") {
                    Button("Alle wiederherstellen", systemImage: "arrow.uturn.backward") { trashed.forEach { $0.restoreFromTrash() } }
                    Button("Papierkorb leeren …", systemImage: "trash", role: .destructive) { confirmEmpty = true }
                }.disabled(trashed.isEmpty)
            }
        }
        if selecting {
            ToolbarItem(placement: .topBarLeading) {
                Button(selected.count == visible.count ? String(localized: "Keine") : String(localized: "Alle")) {
                    selected = selected.count == visible.count ? [] : Set(visible.map(\.id))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Fertig") { selecting = false; selected = [] }
            }
            ToolbarItem(placement: .bottomBar) {
                Button("\(selected.count) bearbeiten …", systemImage: "slider.horizontal.3") { showBulk = true }
                    .disabled(selected.isEmpty)
            }
            if filter != .trash {
                ToolbarItem(placement: .bottomBar) {
                    Button("Senden …", systemImage: "paperplane") { ItemSender.send(visible.filter { selected.contains($0.id) }) }
                        .disabled(selected.isEmpty)
                }
            }
        } else {
            normalToolbar
        }
    }

    @ToolbarContentBuilder
    private var normalToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Typ", selection: $kind) {
                    Text("Alle Typen").tag(MediaKind?.none)
                    ForEach(MediaKind.allCases) { Text($0.title).tag(MediaKind?.some($0)) }
                }
                if !isSeries {
                    Picker("Sortierung", selection: $sortRaw) {
                        ForEach(SortKey.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                }
                if layoutRaw != "spines" {
                    Button("Auswählen", systemImage: "checkmark.circle") { selecting = true }
                }
                Picker("Darstellung", selection: $layoutRaw) {
                    Label("Raster", systemImage: "square.grid.2x2").tag("grid")
                    Label("3D-Regal", systemImage: "cube").tag("3d")
                    Label("Regal mit Buchrücken", systemImage: "books.vertical").tag("spines")
                    Label("Liste", systemImage: "list.bullet").tag("list")
                }
            } label: {
                Image(systemName: kind == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if BarcodeScannerView.isAvailable {
                    Button("Strichcode scannen", systemImage: "barcode.viewfinder") { addRequest = AddRequest(start: .scan) }
                    Button("Mehrere Strichcodes scannen", systemImage: "barcode.viewfinder") { showBatch = true }
                }
                if CardScannerView.isAvailable {
                    Button("Karte fotografieren", systemImage: "camera.viewfinder") { addRequest = AddRequest(start: .card) }
                }
                if CardScannerView.isAvailable {
                    Button("Platte fotografieren", systemImage: "opticaldisc") { addRequest = AddRequest(start: .album) }
                }
                Button("Titel suchen", systemImage: "magnifyingglass") { addRequest = AddRequest(start: .search) }
                Button("Von Hand eintragen", systemImage: "square.and.pencil") { addRequest = AddRequest(start: .manual) }
            } label: {
                Image(systemName: "plus")
            }
        }
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            if let info = seriesInfo { Text(info).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var gridView: some View {
        ScrollView {
            header.padding(.top, 4)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 14)], spacing: 18) {
                if showsGuide {
                    NavigationLink { BeginnerGuideView() } label: { GuideCell() }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Entfernen", role: .destructive) { guideHidden = true } }
                }
                if showsWelcome {
                    NavigationLink { WelcomeDetail() } label: { WelcomeCell() }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Entfernen", role: .destructive) { welcomeHidden = true } }
                }
                ForEach(visible) { item in
                    if selecting {
                        Button { toggle(item) } label: { gridCell(item).overlay(alignment: .topTrailing) { selectionMark(item) } }
                            .buttonStyle(.plain)
                    } else {
                        NavigationLink(value: item) { gridCell(item) }
                            .buttonStyle(.plain)
                            .contextMenu { contextActions(item) }
                    }
                }
            }
            .padding()
        }
    }

    private func gridCell(_ item: Item) -> some View {
        VStack(spacing: 4) {
            Group {
                if layoutRaw == "3d" { Item3DThumb(item: item) } else { ItemCoverView(item: item) }
            }
            .frame(height: layoutRaw == "3d" ? 170 : 150, alignment: .bottom)
            Text(item.title).font(.caption).lineLimit(2).multilineTextAlignment(.center)
            if !item.creator.isEmpty {
                Text(item.creator).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func toggle(_ item: Item) {
        if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
    }

    @ViewBuilder private func selectionMark(_ item: Item) -> some View {
        let on = selected.contains(item.id)
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(on ? Color.accentColor : .secondary)
            .background(Circle().fill(.background))
            .padding(4)
    }

    private var listView: some View {
        List(selection: $selected) {
            Section(footer: header) {
                if showsGuide {
                    NavigationLink { BeginnerGuideView() } label: { GuideRow() }
                        .swipeActions(edge: .trailing) { Button("Entfernen", role: .destructive) { guideHidden = true } }
                }
                if showsWelcome {
                    NavigationLink { WelcomeDetail() } label: { WelcomeRow() }
                        .swipeActions(edge: .trailing) { Button("Entfernen", role: .destructive) { welcomeHidden = true } }
                }
                ForEach(visible) { item in
                    NavigationLink(value: item) { listRow(item) }
                        .contextMenu { contextActions(item) }
                        .swipeActions(edge: .trailing) { Button(item.isTrashed ? String(localized: "Endgültig löschen") : String(localized: "Entfernen"), role: .destructive) { remove(item) } }
                        .swipeActions(edge: .leading) {
                            if item.isTrashed { Button("Wiederherstellen") { item.restoreFromTrash() }.tint(.blue) } else {
                            Button(item.isSold ? String(localized: "Verkauf bearbeiten") : String(localized: "Verkauft")) { soldItem = item }.tint(.green)
                            Button(item.isWishlist ? String(localized: "Ins Regal") : String(localized: "Wunschliste")) { item.isWishlist.toggle() }.tint(.pink)
                            }
                        }
                }
            }
        }
    }

    private func listRow(_ item: Item) -> some View {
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

    private func remove(_ item: Item) {
        if item.isTrashed { context.delete(item) } else { item.moveToTrash() }
    }

    @ViewBuilder
    private func contextActions(_ item: Item) -> some View {
        if item.isTrashed {
            Button("Wiederherstellen", systemImage: "arrow.uturn.backward") { item.restoreFromTrash() }
            Button("Endgültig löschen", systemImage: "trash", role: .destructive) { remove(item) }
        } else {
        contextActionsLive(item)
        }
    }

    @ViewBuilder
    private func contextActionsLive(_ item: Item) -> some View {
        Button(item.isWishlist ? String(localized: "Ins Regal stellen") : String(localized: "Auf die Wunschliste"),
               systemImage: item.isWishlist ? "books.vertical" : "heart") {
            item.isWishlist.toggle()
        }
        if item.isOwned {
            Button("Inserat vorbereiten …", systemImage: "square.and.arrow.up") { listingItem = item }
            Button("Als verkauft eintragen …", systemImage: "checkmark.seal") { soldItem = item }
            Button(item.forSale ? String(localized: "Nicht mehr zum Verkauf") : String(localized: "Zum Verkauf anbieten"), systemImage: "tag") {
                item.forSale.toggle()
            }
        }
        Button("Senden …", systemImage: "paperplane") { ItemSender.send([item]) }
        Button("Entfernen", systemImage: "trash", role: .destructive) { remove(item) }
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

/// Wählt die passende Ansicht für den Eintrag der Seitenleiste.
struct IOSDetailView: View {
    let filter: IOSFilter
    var body: some View {
        switch filter {
        case .stats: IOSStatsScreen()
        case .recommendations: IOSRecommendationsScreen()
        case .hitFinder: IOSHitFinderScreen()
        case .reports: ReportsView()
        case .ebayOnline: IOSEbayOnlineView()
        case .friends: FriendsView()
        case .settings: IOSSettingsView()
        case .lent: LoansView()
        default: LibraryView(filter: filter)
        }
    }
}

struct IOSRecommendationsScreen: View {
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]

    var body: some View {
        RecommendationsView(items: items)
            .navigationTitle("Empfehlungen")
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct IOSHitFinderScreen: View {
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]

    var body: some View {
        HitFinderView(items: items, embedded: true)
            .navigationTitle("Hit-Finder")
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct IOSStatsScreen: View {
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @Query private var snapshots: [ValueSnapshot]

    var body: some View {
        StatsView(items: items.filter(\.isOwned), snapshots: snapshots, sold: items.filter(\.isSold))
            .navigationTitle("Statistik")
            .navigationBarTitleDisplayMode(.inline)
    }
}
