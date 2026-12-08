import SwiftData
import SwiftUI

/// Liste aller Ansichten: auf dem iPad als Seitenleiste, auf dem iPhone als Startliste hinter dem Zurück-Pfeil.
struct IOSSidebarView: View {
    @Binding var selection: IOSFilter?
    let items: [Item]
    @Query(filter: #Predicate<Item> { $0.trashedAt != nil }) private var trashed: [Item]
    @Query(sort: \SmartShelf.createdAt) private var shelves: [SmartShelf]
    @Environment(\.modelContext) private var context
    @State private var editing: SmartShelf?
    @State private var editingIsNew = false

    private var owned: [Item] { items.filter(\.isOwned) }
    private var seriesNames: [String] { SeriesInfo.names(in: items) }
    private var tags: [String] {
        Array(Set(owned.flatMap(\.tags))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        List(selection: $selection) {
            shelfSection
            statusSection
            readingSection
            seriesSection
            smartSection
            tagSection
            moreSection
        }
        .navigationTitle("Regal")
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
            ForEach(MediaKind.allCases) { kind in
                row(kind.title, kind.symbol, .kind(kind))
            }
        }
    }

    private var statusSection: some View {
        Section("Status") {
            row(String(localized: "Verliehen"), "person.crop.circle.badge.clock", .lent)
            row(String(localized: "Ausgeliehen"), "arrow.down.circle", .borrowed)
            row(String(localized: "Wunschliste"), "heart", .wishlist)
            row(String(localized: "Zu verkaufen"), "tag", .forSale)
            row(String(localized: "Verkauft"), "checkmark.seal", .sold)
        }
    }

    private var readingSection: some View {
        Section("Lesen und Nutzung") {
            row(String(localized: "Noch offen"), "bookmark", .readStatus(.backlog))
            row(String(localized: "Gerade in Benutzung"), "book", .readStatus(.inProgress))
            row(String(localized: "Erledigt"), "checkmark.circle", .readStatus(.done))
        }
    }

    @ViewBuilder private var seriesSection: some View {
        if !seriesNames.isEmpty {
            Section("Reihen") {
                ForEach(seriesNames, id: \.self) { name in
                    row(name, "books.vertical.circle", .series(name))
                }
            }
        }
    }

    private var smartSection: some View {
        Section("Intelligent") {
            row(String(localized: "Wertvoll"), "eurosign.circle", .valuable)
            row(String(localized: "Ohne Preis"), "questionmark.circle", .noValue)
            ForEach(shelves) { shelf in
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
        if !tags.isEmpty {
            Section("Tags") {
                ForEach(tags, id: \.self) { tag in
                    row(tag, "number", .tag(tag))
                }
            }
        }
    }

    private var moreSection: some View {
        Section {
            Label("Statistik", systemImage: "chart.bar.xaxis").tag(IOSFilter.stats)
            Label("Empfehlungen", systemImage: "sparkles").tag(IOSFilter.recommendations)
            Label("Berichte und Etiketten", systemImage: "doc.richtext").tag(IOSFilter.reports)
            Label("Bei eBay online", systemImage: "cart").badge(items.filter { $0.ebayListingID != nil }.count).tag(IOSFilter.ebayOnline)
            Label("Papierkorb", systemImage: "trash").badge(trashed.count).tag(IOSFilter.trash)
            Label("Einstellungen", systemImage: "gearshape").tag(IOSFilter.settings)
        }
    }
}
