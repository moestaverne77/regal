import SwiftData
import SwiftUI

/// Bei eBay eingestellte Artikel mit dem zuletzt am Mac abgefragten Stand (Preis, Aufrufe, Beobachter), per iCloud.
struct IOSEbayOnlineView: View {
    @Query(filter: #Predicate<Item> { $0.ebayListingID != nil && $0.trashedAt == nil }) private var items: [Item]
    @State private var search = ""
    @AppStorage("ebayOnlineOrder") private var orderRaw = "title"
    @AppStorage("ebayOnlineDescending") private var descending = false

    private let orders: [(String, String)] = [
        ("title", String(localized: "Titel")), ("price", String(localized: "Preis")), ("views", String(localized: "Aufrufe")),
        ("watchers", String(localized: "Beobachter")), ("added", String(localized: "Zuletzt hinzugefügt"))]

    private var list: [Item] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let base = q.isEmpty ? items : items.filter { $0.matches(q) }
        func number(_ i: Item) -> Double {
            switch orderRaw {
            case "price": return i.ebayPrice ?? -1
            case "views": return Double(i.ebayViews ?? -1)
            case "watchers": return Double(i.ebayWatchers ?? -1)
            default: return i.addedAt.timeIntervalSince1970
            }
        }
        return base.sorted { a, b in
            if orderRaw == "title" {
                let r = a.title.localizedStandardCompare(b.title) == .orderedAscending
                return descending ? !r : r
            }
            let x = number(a), y = number(b)
            if x == y { return a.title.localizedStandardCompare(b.title) == .orderedAscending }
            return descending ? x > y : x < y
        }
    }

    private var summary: String {
        let active = items.filter { $0.ebayStatus == "Active" }
        let views = active.compactMap(\.ebayViews).reduce(0, +)
        let watchers = active.compactMap(\.ebayWatchers).reduce(0, +)
        return String(localized: "\(active.count) online · \(views) Aufrufe · \(watchers) Beobachter")
    }

    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView("Noch nichts bei eBay eingestellt", systemImage: "cart",
                                       description: Text("Artikel, die du am Mac bei eBay einstellst, erscheinen hier."))
            } else {
                List {
                    Section(footer: Text("Der Stand wird am Mac abgefragt und über iCloud übertragen. Öffne „Bei eBay online“ am Mac und tippe auf „Aktualisieren“, um ihn zu erneuern.")) {
                        ForEach(list) { row($0) }
                    }
                }
            }
        }
        .navigationTitle("Bei eBay online")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: Text("Regal durchsuchen"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Sortieren", systemImage: "arrow.up.arrow.down") {
                    Picker("Sortierung", selection: $orderRaw) { ForEach(orders, id: \.0) { Text($0.1).tag($0.0) } }
                    Divider()
                    Picker("Reihenfolge", selection: $descending) {
                        Text("Aufsteigend").tag(false)
                        Text("Absteigend").tag(true)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 6).background(.bar)
        }
    }

    private func statusText(_ i: Item) -> (String, Color) {
        switch i.ebayStatus {
        case "Active": return (String(localized: "Online"), .green)
        case "Completed", "Ended": return (i.ebayStatus == "Completed" && i.soldAt != nil ? String(localized: "Verkauft") : String(localized: "Beendet"), .secondary)
        case "": return (String(localized: "Noch nicht abgefragt"), .secondary)
        default: return (i.ebayStatus, .secondary)
        }
    }

    private func row(_ i: Item) -> some View {
        let (text, color) = statusText(i)
        return NavigationLink(value: i) {
            HStack(spacing: 12) {
                ItemCoverView(item: i, maxPixel: 160).frame(width: 40, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(i.title).lineLimit(2)
                    HStack(spacing: 6) {
                        Text(text).foregroundStyle(color)
                        if let p = i.ebayPrice { Text("· " + p.formatted(.currency(code: "EUR"))) }
                    }
                    .font(.caption)
                    if let t = i.ebayCheckedAt {
                        Text("Stand: \(t.formatted(.relative(presentation: .named)))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Label(i.ebayViews.map(String.init) ?? "–", systemImage: "eye")
                    Label(i.ebayWatchers.map(String.init) ?? "–", systemImage: "heart")
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}
