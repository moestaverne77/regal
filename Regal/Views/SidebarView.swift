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
            ItemUndo.shared.change(String(localized: "Verschieben"), hits) { hits.forEach(apply) }
            return !hits.isEmpty
        }
    }
}

/// Welche Einträge der Seitenleiste ausgeblendet sind (z. B. wenn nur LPs archiviert werden).
enum SidebarConfig {
    static let key = "sidebarHidden"

    static func set(_ raw: String) -> Set<String> { Set(raw.split(separator: ",").map(String.init)) }
    static func raw(_ ids: Set<String>) -> String { ids.sorted().joined(separator: ",") }

    /// Neue Typen (Sammelkarten, LEGO, Comics) erscheinen erst, wenn es den ersten Artikel dieses Typs gibt;
    /// so tauchen sie nicht ungefragt bei jemandem auf, der z. B. nur LPs sammelt. Einmalig pro Gerät.
    static func hideNewKindsOnce() {
        let flag = "sidebarNewKinds1"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        UserDefaults.standard.set(true, forKey: flag)
        var ids = set(UserDefaults.standard.string(forKey: key) ?? "")
        ids.formUnion(["kind:card", "kind:lego", "kind:comic"])
        UserDefaults.standard.set(raw(ids), forKey: key)
    }

    /// Kennung des Seitenleisten-Eintrags, zu dem ein Filter gehört.
    static func id(for filter: ShelfFilter) -> String? {
        switch filter {
        case .all: nil
        case .kind(let k): "kind:\(k.rawValue)"
        case .readStatus: "reading"
        case .series: "series"
        case .language: "languages"
        case .smart(let uid): "smart:\(uid)"
        case .tag: "tags"
        default: filter.stored
        }
    }
}

private struct SidebarCounts: Equatable {
    var kinds: [String: Int]
    var lent, borrowed, wishlist, forSale, sold, trash, ebay, discogs: Int
}

struct SidebarView: View {
    let items: [Item]
    var trashedCount = 0
    @Binding var filter: ShelfFilter?
    @Query(sort: \SmartShelf.createdAt) private var smartShelves: [SmartShelf]
    @Environment(\.modelContext) private var context
    @State private var editing: SmartShelf?
    @State private var editingIsNew = false
    @AppStorage(SidebarConfig.key) private var hiddenRaw = ""
    @State private var showCustomize = false
    @State private var lastCounts: SidebarCounts?

    private let statusIDs = ["lent", "borrowed", "wishlist", "forSale", "sold", "sell", "ebayOnline", "discogsOnline", "trash"]
    private var hidden: Set<String> { SidebarConfig.set(hiddenRaw) }
    private func shown(_ id: String) -> Bool { !hidden.contains(id) }

    private var counts: SidebarCounts {
        SidebarCounts(
            kinds: Dictionary(grouping: items.filter { $0.isOwned }, by: { $0.kind.rawValue }).mapValues(\.count),
            lent: items.filter { $0.isOwned && $0.activeLoan != nil }.count,
            borrowed: items.filter(\.isBorrowed).count,
            wishlist: items.filter(\.isWishlist).count,
            forSale: items.filter { $0.isOwned && $0.forSale }.count,
            sold: items.filter(\.isSold).count,
            trash: trashedCount,
            ebay: Set(items.compactMap(\.ebayListingID)).count,
            discogs: items.filter { $0.discogsListingID != nil }.count)
    }

    /// Wird etwas Ausgeblendetes benutzt (Artikel zum Verkauf, auf die Wunschliste, in eine andere Kategorie …), erscheint es wieder.
    private func revealUsed(old: SidebarCounts?, new: SidebarCounts) {
        defer { lastCounts = new }
        guard let old else { return }
        var reveal: [String] = []
        for (kind, n) in new.kinds where n > (old.kinds[kind] ?? 0) { reveal.append("kind:\(kind)") }
        if new.lent > old.lent { reveal.append("lent") }
        if new.borrowed > old.borrowed { reveal.append("borrowed") }
        if new.wishlist > old.wishlist { reveal.append("wishlist") }
        if new.forSale > old.forSale { reveal += ["forSale", "sell"] }
        if new.sold > old.sold { reveal.append("sold") }
        if new.trash > old.trash { reveal.append("trash") }
        if new.ebay > old.ebay { reveal.append("ebayOnline") }
        if new.discogs > old.discogs { reveal.append("discogsOnline") }
        let now = hidden.subtracting(reveal)
        if now != hidden { hiddenRaw = SidebarConfig.raw(now) }
    }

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
                ForEach(MediaKind.allCases.filter { shown("kind:\($0.rawValue)") }) { kind in
                    Label(kind.title, systemImage: kind.symbol)
                        .badge(owned.filter { $0.kind == kind }.count)
                        .tag(ShelfFilter.kind(kind))
                        .itemDrop(items) { $0.kind = kind }
                }
            }
            if statusIDs.contains(where: shown) { Section("Status") {
                if shown("lent") {
                    Label("Verleihen", systemImage: "person.crop.circle.badge.clock")
                        .badge(owned.filter { $0.activeLoan != nil }.count).tag(ShelfFilter.lent)
                }
                if shown("borrowed") {
                    Label("Ausgeliehen", systemImage: "arrow.down.circle")
                        .badge(items.filter(\.isBorrowed).count).tag(ShelfFilter.borrowed)
                }
                if shown("wishlist") {
                    Label("Wunschliste", systemImage: "heart")
                        .badge(items.filter(\.isWishlist).count).tag(ShelfFilter.wishlist)
                        .itemDrop(items) { $0.isWishlist = true }
                }
                if shown("forSale") {
                    Label("Zu verkaufen", systemImage: "tag")
                        .badge(owned.filter(\.forSale).count).tag(ShelfFilter.forSale)
                        .itemDrop(items) { $0.forSale = true; $0.isWishlist = false }
                }
                if shown("sold") {
                    Label("Verkauft", systemImage: "checkmark.seal")
                        .badge(items.filter(\.isSold).count).tag(ShelfFilter.sold)
                }
                if shown("sell") {
                    Label("Verkaufssuche", systemImage: "eurosign.arrow.circlepath").tag(ShelfFilter.sell)
                        .itemDrop(items) { $0.forSale = true; $0.isWishlist = false }
                }
                if shown("ebayOnline") {
                    Label("Bei eBay online", systemImage: "cart")
                        .badge(Set(items.compactMap(\.ebayListingID)).count).tag(ShelfFilter.ebayOnline)
                }
                if shown("discogsOnline") {
                    Label("Bei Discogs online", systemImage: "opticaldisc")
                        .badge(items.filter { $0.discogsListingID != nil }.count).tag(ShelfFilter.discogsOnline)
                }
                if shown("trash") {
                    Label("Papierkorb", systemImage: "trash")
                        .badge(trashedCount).tag(ShelfFilter.trash)
                }
            } }
            if shown("reading") { Section("Lesen und Nutzung") {
                Label("Noch offen", systemImage: "bookmark")
                    .badge(owned.filter { $0.status == .backlog }.count).tag(ShelfFilter.readStatus(.backlog))
                Label("Gerade in Benutzung", systemImage: "book")
                    .badge(owned.filter { $0.status == .inProgress }.count).tag(ShelfFilter.readStatus(.inProgress))
                Label("Erledigt", systemImage: "checkmark.circle")
                    .badge(owned.filter { $0.status == .done }.count).tag(ShelfFilter.readStatus(.done))
            } }
            if !seriesNames.isEmpty && shown("series") {
                Section("Reihen") {
                    ForEach(seriesNames, id: \.self) { name in
                        Label(name, systemImage: "books.vertical.circle")
                            .badge(items.filter { SeriesInfo.same($0.series, name) && !$0.isSold && !$0.isBorrowed && !$0.isWishlist }.count)
                            .tag(ShelfFilter.series(name))
                    }
                }
            }
            if !languageCodes.isEmpty && shown("languages") {
                Section("Sprachen") {
                    ForEach(languageCodes, id: \.self) { code in
                        Label(Languages.name(code), systemImage: "character.bubble")
                            .badge(owned.filter { $0.language == code }.count)
                            .tag(ShelfFilter.language(code))
                    }
                }
            }
            if shown("valuable") || shown("noValue") {
                Section("Intelligent") {
                    if shown("valuable") {
                        Label("Wertvoll (ab \(Int(valuableThreshold)) €)", systemImage: "eurosign.circle")
                            .badge(owned.filter { ($0.valueMedian ?? 0) >= valuableThreshold }.count).tag(ShelfFilter.valuable)
                    }
                    if shown("noValue") {
                        Label("Ohne Preis", systemImage: "questionmark.circle")
                            .badge(owned.filter { $0.valueMedian == nil }.count).tag(ShelfFilter.noValue)
                    }
                }
            }
            Section("Eigene Regale") {
                ForEach(smartShelves.filter { shown("smart:\($0.uid)") }) { shelf in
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
            if !tags.isEmpty && shown("tags") {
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
            if shown("friends") {
                Section("Teilen") {
                    Label("Freunde", systemImage: "person.2").tag(ShelfFilter.friends)
                }
            }
            Section("Auswertung") {
                if shown("stats") { Label("Statistik", systemImage: "chart.bar.xaxis").tag(ShelfFilter.stats) }
                if shown("recommendations") { Label("Empfehlungen", systemImage: "sparkles").tag(ShelfFilter.recommendations) }
                if shown("hitFinder") { Label("Hit-Finder", systemImage: "music.note.list").padding(.leading, 18).tag(ShelfFilter.hitFinder) }
                Button("Seitenleiste anpassen …", systemImage: "slider.horizontal.3") { showCustomize = true }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .contextMenu { Button("Seitenleiste anpassen …") { showCustomize = true } }
        .onAppear { SidebarConfig.hideNewKindsOnce(); lastCounts = counts }
        .onChange(of: counts) { old, new in revealUsed(old: lastCounts ?? old, new: new) }
        .onChange(of: hiddenRaw) {
            if let f = filter, let id = SidebarConfig.id(for: f), hidden.contains(id) { filter = .all }
        }
        .sheet(isPresented: $showCustomize) { SidebarCustomizeSheet() }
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

/// Einträge der Seitenleiste ein- und ausblenden.
struct SidebarCustomizeSheet: View {
    @Query(sort: \SmartShelf.createdAt) private var smartShelves: [SmartShelf]
    @AppStorage(SidebarConfig.key) private var hiddenRaw = ""
    @Environment(\.dismiss) private var dismiss

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { !SidebarConfig.set(hiddenRaw).contains(id) },
                set: { on in
                    var ids = SidebarConfig.set(hiddenRaw)
                    if on { ids.remove(id) } else { ids.insert(id) }
                    hiddenRaw = SidebarConfig.raw(ids)
                })
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Text("Blende aus, was du nicht brauchst, z. B. alles außer Schallplatten. Wird etwas Ausgeblendetes benutzt (etwa ein Artikel zum Verkauf), erscheint es automatisch wieder.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Section("Regal") {
                    ForEach(MediaKind.allCases) { Toggle($0.title, isOn: binding("kind:\($0.rawValue)")) }
                }
                Section("Status") {
                    Toggle("Verleihen", isOn: binding("lent"))
                    Toggle("Ausgeliehen", isOn: binding("borrowed"))
                    Toggle("Wunschliste", isOn: binding("wishlist"))
                    Toggle("Zu verkaufen", isOn: binding("forSale"))
                    Toggle("Verkauft", isOn: binding("sold"))
                    Toggle("Verkaufssuche", isOn: binding("sell"))
                    Toggle("Bei eBay online", isOn: binding("ebayOnline"))
                    Toggle("Bei Discogs online", isOn: binding("discogsOnline"))
                    Toggle("Papierkorb", isOn: binding("trash"))
                }
                if !smartShelves.isEmpty {
                    Section("Eigene Regale") {
                        ForEach(smartShelves) { Toggle($0.name, isOn: binding("smart:\($0.uid)")) }
                    }
                }
                Section("Weitere") {
                    Toggle("Lesen und Nutzung", isOn: binding("reading"))
                    Toggle("Reihen", isOn: binding("series"))
                    Toggle("Sprachen", isOn: binding("languages"))
                    Toggle("Wertvoll", isOn: binding("valuable"))
                    Toggle("Ohne Preis", isOn: binding("noValue"))
                    Toggle("Tags", isOn: binding("tags"))
                    Toggle("Statistik", isOn: binding("stats"))
                    Toggle("Empfehlungen", isOn: binding("recommendations"))
                    Toggle("Hit-Finder", isOn: binding("hitFinder"))
                    Toggle("Freunde", isOn: binding("friends"))
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Alles einblenden") { hiddenRaw = "" }
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 420, height: 560)
    }
}
