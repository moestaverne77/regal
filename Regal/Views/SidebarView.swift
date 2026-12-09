import SwiftData
import SwiftUI

let valuableThreshold = 20.0

/// Nutzlast für Drag & Drop: Artikel werden über ihre uid weitergegeben.
enum ItemDrag {
    static let prefix = "regal-item:"
    /// Gehört der gezogene Artikel zur Auswahl, wandert die ganze Auswahl mit.
    static func payload(_ item: Item, among selected: [Item]) -> String {
        let group = selected.contains { $0.uid == item.uid } ? selected : [item]
        return prefix + group.map(\.uid).joined(separator: ",")
    }
    static func uids(from payloads: [String]) -> [String] {
        payloads.flatMap { p -> [String] in
            guard p.hasPrefix(prefix) else { return [] }
            return p.dropFirst(prefix.count).split(separator: ",").map(String.init)
        }
    }
}

private extension View {
    /// Macht eine Sidebar-Zeile zum Ablageziel für gezogene Artikel.
    func itemDrop(_ items: [Item], apply: @escaping (Item) -> Void) -> some View {
        dropDestination(for: String.self) { payloads, _ in
            let uids = Set(payloads.flatMap { p -> [String] in
                guard p.hasPrefix(ItemDrag.prefix) else { return [] }
                return p.dropFirst(ItemDrag.prefix.count).split(separator: ",").map(String.init)
            })
            let hits = items.filter { uids.contains($0.uid) }
            hits.forEach(apply)
            return !hits.isEmpty
        }
    }
}

struct SidebarView: View {
    let items: [Item]
    var trashedCount = 0
    @Binding var filter: ShelfFilter?
    @Query(sort: \SmartShelf.createdAt) private var smartShelves: [SmartShelf]
    @Environment(\.modelContext) private var context
    @State private var editing: SmartShelf?
    @State private var editingIsNew = false

    private var owned: [Item] { items.filter(\.isOwned) }
    private var seriesNames: [String] { SeriesInfo.names(in: items) }
    /// Sprachen, die in der Sammlung vorkommen, mit Anzahl (häufigste zuerst).
    private var languageCodes: [String] {
        let counts = Dictionary(grouping: owned.filter { !$0.language.isEmpty }, by: \.language).mapValues(\.count)
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : Languages.name($0) < Languages.name($1) }
    }
    private var tags: [String] { Array(Set(owned.flatMap(\.tags))).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    var body: some View {
        List(selection: $filter) {
            Section("Regal") {
                Label("Alle Artikel", systemImage: "books.vertical").badge(owned.count).tag(ShelfFilter.all)
                    .itemDrop(items) { $0.isWishlist = false; $0.isBorrowed = false }
                ForEach(MediaKind.allCases) { kind in
                    Label(kind.title, systemImage: kind.symbol)
                        .badge(owned.filter { $0.kind == kind }.count)
                        .tag(ShelfFilter.kind(kind))
                        .itemDrop(items) { $0.kind = kind }
                }
            }
            Section("Status") {
                Label("Verliehen", systemImage: "person.crop.circle.badge.clock")
                    .badge(owned.filter { $0.activeLoan != nil }.count).tag(ShelfFilter.lent)
                Label("Ausgeliehen", systemImage: "arrow.down.circle")
                    .badge(items.filter(\.isBorrowed).count).tag(ShelfFilter.borrowed)
                Label("Wunschliste", systemImage: "heart")
                    .badge(items.filter(\.isWishlist).count).tag(ShelfFilter.wishlist)
                    .itemDrop(items) { $0.isWishlist = true }
                Label("Zu verkaufen", systemImage: "tag")
                    .badge(owned.filter(\.forSale).count).tag(ShelfFilter.forSale)
                    .itemDrop(items) { $0.forSale = true; $0.isWishlist = false }
                Label("Verkauft", systemImage: "checkmark.seal")
                    .badge(items.filter(\.isSold).count).tag(ShelfFilter.sold)
                Label("Verkaufssuche", systemImage: "eurosign.arrow.circlepath").tag(ShelfFilter.sell)
                    .itemDrop(items) { $0.forSale = true; $0.isWishlist = false }
                Label("Bei eBay online", systemImage: "cart")
                    .badge(Set(items.compactMap(\.ebayListingID)).count).tag(ShelfFilter.ebayOnline)
                Label("Bei Discogs online", systemImage: "opticaldisc")
                    .badge(items.filter { $0.discogsListingID != nil }.count).tag(ShelfFilter.discogsOnline)
                Label("Papierkorb", systemImage: "trash")
                    .badge(trashedCount).tag(ShelfFilter.trash)
            }
            Section("Lesen und Nutzung") {
                Label("Noch offen", systemImage: "bookmark")
                    .badge(owned.filter { $0.status == .backlog }.count).tag(ShelfFilter.readStatus(.backlog))
                Label("Gerade in Benutzung", systemImage: "book")
                    .badge(owned.filter { $0.status == .inProgress }.count).tag(ShelfFilter.readStatus(.inProgress))
                Label("Erledigt", systemImage: "checkmark.circle")
                    .badge(owned.filter { $0.status == .done }.count).tag(ShelfFilter.readStatus(.done))
            }
            if !seriesNames.isEmpty {
                Section("Reihen") {
                    ForEach(seriesNames, id: \.self) { name in
                        Label(name, systemImage: "books.vertical.circle")
                            .badge(items.filter { SeriesInfo.same($0.series, name) && !$0.isSold && !$0.isBorrowed && !$0.isWishlist }.count)
                            .tag(ShelfFilter.series(name))
                    }
                }
            }
            if !languageCodes.isEmpty {
                Section("Sprachen") {
                    ForEach(languageCodes, id: \.self) { code in
                        Label(Languages.name(code), systemImage: "character.bubble")
                            .badge(owned.filter { $0.language == code }.count)
                            .tag(ShelfFilter.language(code))
                    }
                }
            }
            Section("Intelligent") {
                Label("Wertvoll (ab \(Int(valuableThreshold)) €)", systemImage: "eurosign.circle")
                    .badge(owned.filter { ($0.valueMedian ?? 0) >= valuableThreshold }.count).tag(ShelfFilter.valuable)
                Label("Ohne Preis", systemImage: "questionmark.circle")
                    .badge(owned.filter { $0.valueMedian == nil }.count).tag(ShelfFilter.noValue)
            }
            Section("Eigene Regale") {
                ForEach(smartShelves) { shelf in
                    Label(shelf.name, systemImage: shelf.symbol)
                        .badge(owned.filter(shelf.matches).count)
                        .tag(ShelfFilter.smart(shelf.uid))
                        .contextMenu {
                            Button("Regeln bearbeiten …") { editingIsNew = false; editing = shelf }
                            Button("Löschen", role: .destructive) { context.delete(shelf) }
                        }
                }
                Button("Neues Regal …", systemImage: "plus") {
                    editingIsNew = true
                    editing = SmartShelf(name: "")
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags, id: \.self) { tag in
                        Label(tag, systemImage: "number").tag(ShelfFilter.tag(tag))
                            .itemDrop(items) { item in
                                if !item.tags.contains(tag) {
                                    item.tagsRaw = (item.tags + [tag]).joined(separator: ", ")
                                }
                            }
                    }
                }
            }
            Section("Auswertung") {
                Label("Statistik", systemImage: "chart.bar.xaxis").tag(ShelfFilter.stats)
                Label("Empfehlungen", systemImage: "sparkles").tag(ShelfFilter.recommendations)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let donate = Support.donateURL {
                VStack(spacing: 0) {
                    Divider()
                    Link(destination: donate) {
                        Label("Regal unterstützen", systemImage: "heart.fill")
                            .font(.callout.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(.pink)
                    .padding(12)
                    .help("Gefällt dir Regal? Spendiere einen Kaffee über PayPal.")
                }
                .background(.regularMaterial)
            } else if Distribution.isAppStore {
                VStack(spacing: 0) {
                    Divider()
                    Button { DonationPrompt.shared.showTips = true } label: {
                        Label("Regal unterstützen", systemImage: "heart.fill")
                            .font(.callout.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(.pink)
                    .padding(12)
                    .help("Gefällt dir Regal? Spendiere einen Kaffee.")
                }
                .background(.regularMaterial)
            }
        }
        .navigationTitle("Regal")
        .sheet(item: $editing) { SmartShelfEditor(shelf: $0, isNew: editingIsNew) }
    }
}
