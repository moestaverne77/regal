import SwiftData
import SwiftUI

/// Liste aller Ansichten: auf dem iPad als Seitenleiste, auf dem iPhone als Startliste hinter dem Zurück-Pfeil.
/// Ausgeblendete Einträge der Liste (z. B. wenn nur LPs archiviert werden); gleiche Kennungen wie am Mac.
enum IOSSidebarConfig {
    static let key = "sidebarHidden"
    static func set(_ raw: String) -> Set<String> { Set(raw.split(separator: ",").map(String.init)) }
    static func raw(_ ids: Set<String>) -> String { ids.sorted().joined(separator: ",") }

    /// Neue Typen (Sammelkarten, LEGO, Comics) erscheinen erst mit dem ersten Artikel dieses Typs. Einmalig pro Gerät.
    static func hideNewKindsOnce() {
        let flag = "sidebarNewKinds1"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        UserDefaults.standard.set(true, forKey: flag)
        var ids = set(UserDefaults.standard.string(forKey: key) ?? "")
        ids.formUnion(["kind:card", "kind:lego", "kind:comic"])
        UserDefaults.standard.set(raw(ids), forKey: key)
    }

    static func id(for filter: IOSFilter) -> String? {
        switch filter {
        case .kind(let k): "kind:\(k.rawValue)"
        case .lent: "lent"
        case .borrowed: "borrowed"
        case .wishlist: "wishlist"
        case .forSale: "forSale"
        case .sold: "sold"
        case .readStatus: "reading"
        case .series: "series"
        case .valuable: "valuable"
        case .noValue: "noValue"
        case .smart(let uid): "smart:\(uid)"
        case .tag: "tags"
        case .stats: "stats"
        case .recommendations: "recommendations"
        case .hitFinder: "hitFinder"
        case .ebayOnline: "ebayOnline"
        case .friends: "friends"
        case .trash: "trash"
        default: nil
        }
    }
}

private struct IOSSidebarCounts: Equatable {
    var kinds: [String: Int]
    var lent, borrowed, wishlist, forSale, sold, trash, ebay: Int
}

struct IOSSidebarView: View {
    @Binding var selection: IOSFilter?
    let items: [Item]
    @Query(filter: #Predicate<Item> { $0.trashedAt != nil }) private var trashed: [Item]
    @Query(sort: \SmartShelf.createdAt) private var shelves: [SmartShelf]
    @Environment(\.modelContext) private var context
    @State private var editing: SmartShelf?
    @State private var editingIsNew = false
    @AppStorage(IOSSidebarConfig.key) private var hiddenRaw = ""
    @State private var showCustomize = false
    @State private var lastCounts: IOSSidebarCounts?
    @State private var showSetup = false
    @State private var setupTick = 0
    @AppStorage("setupManualDone") private var setupManualRaw = ""
    @Environment(\.scenePhase) private var scenePhase

    private var hidden: Set<String> { IOSSidebarConfig.set(hiddenRaw) }
    private func shown(_ id: String) -> Bool { !hidden.contains(id) }

    private var counts: IOSSidebarCounts {
        IOSSidebarCounts(
            kinds: Dictionary(grouping: items.filter(\.isOwned), by: { $0.kind.rawValue }).mapValues(\.count),
            lent: items.filter { $0.isOwned && $0.activeLoan != nil }.count,
            borrowed: items.filter(\.isBorrowed).count,
            wishlist: items.filter(\.isWishlist).count,
            forSale: items.filter { $0.isOwned && $0.forSale }.count,
            sold: items.filter(\.isSold).count,
            trash: trashed.count,
            ebay: items.filter { $0.ebayListingID != nil }.count)
    }

    /// Wird etwas Ausgeblendetes benutzt, erscheint es automatisch wieder.
    private func revealUsed(old: IOSSidebarCounts, new: IOSSidebarCounts) {
        defer { lastCounts = new }
        var reveal: [String] = []
        for (kind, n) in new.kinds where n > (old.kinds[kind] ?? 0) { reveal.append("kind:\(kind)") }
        if new.lent > old.lent { reveal.append("lent") }
        if new.borrowed > old.borrowed { reveal.append("borrowed") }
        if new.wishlist > old.wishlist { reveal.append("wishlist") }
        if new.forSale > old.forSale { reveal.append("forSale") }
        if new.sold > old.sold { reveal.append("sold") }
        if new.trash > old.trash { reveal.append("trash") }
        if new.ebay > old.ebay { reveal.append("ebayOnline") }
        let now = hidden.subtracting(reveal)
        if now != hidden { hiddenRaw = IOSSidebarConfig.raw(now) }
    }

    private var owned: [Item] { items.filter(\.isOwned) }
    private var seriesNames: [String] { SeriesInfo.names(in: items) }
    private var tags: [String] {
        Array(Set(owned.flatMap(\.tags))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        List(selection: $selection) {
            if !SetupBanner.isComplete(manualRaw: setupManualRaw) {
                Section {
                    Button { showSetup = true } label: { SetupBanner() }
                        .listRowBackground(Color.blue.opacity(0.12))
                }
            }
            shelfSection
            statusSection
            readingSection
            seriesSection
            smartSection
            tagSection
            moreSection
        }
        .navigationTitle("Regal")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                let total = IOSSetupStep.all.count
                let done = { _ = setupTick; return IOSSetupProgress.finished(manualRaw: setupManualRaw) }()
                let f = total == 0 ? 1 : Double(done) / Double(total)
                Button { showSetup = true } label: {
                    Label("Einrichtung \(done)/\(total)", systemImage: "checklist").foregroundStyle(IOSSetupProgress.color(f))
                }
                .accessibilityLabel("Einrichtungsassistent, \(done) von \(total) erledigt")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Liste anpassen", systemImage: "slider.horizontal.3") { showCustomize = true }
            }
        }
        .onAppear { IOSSidebarConfig.hideNewKindsOnce(); lastCounts = counts }
        .onChange(of: counts) { old, new in revealUsed(old: lastCounts ?? old, new: new) }
        .onChange(of: hiddenRaw) {
            if let f = selection, let id = IOSSidebarConfig.id(for: f), hidden.contains(id) { selection = .all }
        }
        .sheet(isPresented: $showCustomize) { IOSSidebarCustomizeView() }
        .sheet(isPresented: $showSetup, onDismiss: { setupTick += 1 }) {
            NavigationStack { SetupAssistantIOS().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { showSetup = false } } } }
        }
        .onChange(of: scenePhase) { _, _ in setupTick += 1 }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                SupportButton()
                SyncStatusBar(itemCount: items.count)
            }
        }
        .sheet(item: $editing) { ShelfEditorView(shelf: $0, isNew: editingIsNew) }
    }

    private func row(_ title: String, _ symbol: String, _ filter: IOSFilter, count: Int? = nil) -> some View {
        Label(title, systemImage: symbol)
            .badge(count ?? filter.items(from: items, shelves: shelves).count)
            .tag(filter)
    }

    private var shelfSection: some View {
        Section("Regal") {
            row(String(localized: "Alle Artikel"), "books.vertical", .all)
            ForEach(MediaKind.allCases.filter { shown("kind:\($0.rawValue)") }) { kind in
                row(kind.title, kind.symbol, .kind(kind))
            }
        }
    }

    @ViewBuilder private var statusSection: some View {
        if ["lent", "borrowed", "wishlist", "forSale", "sold"].contains(where: shown) { Section("Status") {
            if shown("lent") { row(String(localized: "Verleihen"), "person.crop.circle.badge.clock", .lent) }
            if shown("borrowed") { row(String(localized: "Ausgeliehen"), "arrow.down.circle", .borrowed) }
            if shown("wishlist") { row(String(localized: "Wunschliste"), "heart", .wishlist) }
            if shown("forSale") { row(String(localized: "Zu verkaufen"), "tag", .forSale) }
            if shown("sold") { row(String(localized: "Verkauft"), "checkmark.seal", .sold) }
        } }
    }

    @ViewBuilder private var readingSection: some View {
        if shown("reading") { Section("Lesen und Nutzung") {
            row(String(localized: "Noch offen"), "bookmark", .readStatus(.backlog))
            row(String(localized: "Gerade in Benutzung"), "book", .readStatus(.inProgress))
            row(String(localized: "Erledigt"), "checkmark.circle", .readStatus(.done))
        } }
    }

    @ViewBuilder private var seriesSection: some View {
        if !seriesNames.isEmpty && shown("series") {
            Section("Reihen") {
                ForEach(seriesNames, id: \.self) { name in
                    row(name, "books.vertical.circle", .series(name))
                }
            }
        }
    }

    private var smartSection: some View {
        Section("Intelligent") {
            if shown("valuable") { row(String(localized: "Wertvoll"), "eurosign.circle", .valuable) }
            if shown("noValue") { row(String(localized: "Ohne Preis"), "questionmark.circle", .noValue) }
            ForEach(shelves.filter { shown("smart:\($0.uid)") }) { shelf in
                row(shelf.name, shelf.symbol, .smart(shelf.uid))
                    .swipeActions(edge: .trailing) {
                        Button("Löschen", role: .destructive) { context.delete(shelf) }
                        Button("Bearbeiten") { editingIsNew = false; editing = shelf }.tint(.blue)
                    }
            }
            Button("Neues Regal …", systemImage: "plus") {
                editingIsNew = true
                editing = SmartShelf(name: "")
            }
        }
    }

    @ViewBuilder private var tagSection: some View {
        if !tags.isEmpty && shown("tags") {
            Section("Tags") {
                ForEach(tags, id: \.self) { tag in
                    row(tag, "number", .tag(tag))
                }
            }
        }
    }

    private var moreSection: some View {
        Section {
            if shown("stats") { Label("Statistik", systemImage: "chart.bar.xaxis").tag(IOSFilter.stats) }
            if shown("recommendations") { Label("Empfehlungen", systemImage: "sparkles").tag(IOSFilter.recommendations) }
            if shown("hitFinder") { Label("Hit-Finder", systemImage: "music.note.list").padding(.leading, 18).tag(IOSFilter.hitFinder) }
            if shown("friends") { Label("Freunde", systemImage: "person.2").tag(IOSFilter.friends) }
            Label("Berichte und Etiketten", systemImage: "doc.richtext").tag(IOSFilter.reports)
            if shown("ebayOnline") { Label("Bei eBay online", systemImage: "cart").badge(items.filter { $0.ebayListingID != nil }.count).tag(IOSFilter.ebayOnline) }
            if shown("trash") { Label("Papierkorb", systemImage: "trash").badge(trashed.count).tag(IOSFilter.trash) }
            Label("Einstellungen", systemImage: "gearshape").tag(IOSFilter.settings)
        }
    }
}

/// Einträge der Liste ein- und ausblenden.
struct IOSSidebarCustomizeView: View {
    @Query(sort: \SmartShelf.createdAt) private var shelves: [SmartShelf]
    @AppStorage(IOSSidebarConfig.key) private var hiddenRaw = ""
    @Environment(\.dismiss) private var dismiss

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { !IOSSidebarConfig.set(hiddenRaw).contains(id) },
                set: { on in
                    var ids = IOSSidebarConfig.set(hiddenRaw)
                    if on { ids.remove(id) } else { ids.insert(id) }
                    hiddenRaw = IOSSidebarConfig.raw(ids)
                })
    }

    var body: some View {
        NavigationStack {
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
                    Toggle("Bei eBay online", isOn: binding("ebayOnline"))
                    Toggle("Papierkorb", isOn: binding("trash"))
                }
                if !shelves.isEmpty {
                    Section("Eigene Regale") {
                        ForEach(shelves) { Toggle($0.name, isOn: binding("smart:\($0.uid)")) }
                    }
                }
                Section("Weitere") {
                    Toggle("Lesen und Nutzung", isOn: binding("reading"))
                    Toggle("Reihen", isOn: binding("series"))
                    Toggle("Wertvoll", isOn: binding("valuable"))
                    Toggle("Ohne Preis", isOn: binding("noValue"))
                    Toggle("Tags", isOn: binding("tags"))
                    Toggle("Statistik", isOn: binding("stats"))
                    Toggle("Empfehlungen", isOn: binding("recommendations"))
                    Toggle("Hit-Finder", isOn: binding("hitFinder"))
                    Toggle("Freunde", isOn: binding("friends"))
                }
                Section {
                    Button("Alles einblenden") { hiddenRaw = "" }
                }
            }
            .navigationTitle("Liste anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
    }
}
