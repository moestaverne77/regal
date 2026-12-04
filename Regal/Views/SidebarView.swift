import SwiftUI

let valuableThreshold = 20.0

struct SidebarView: View {
    let items: [Item]
    @Binding var filter: ShelfFilter?

    private var owned: [Item] { items.filter { !$0.isWishlist } }
    private var tags: [String] { Array(Set(owned.flatMap(\.tags))).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    var body: some View {
        List(selection: $filter) {
            Section("Regal") {
                Label("Alle Artikel", systemImage: "books.vertical").badge(owned.count).tag(ShelfFilter.all)
                ForEach(MediaKind.allCases) { kind in
                    Label(kind.title, systemImage: kind.symbol)
                        .badge(owned.filter { $0.kind == kind }.count)
                        .tag(ShelfFilter.kind(kind))
                }
            }
            Section("Status") {
                Label("Verliehen", systemImage: "person.crop.circle.badge.clock")
                    .badge(owned.filter { $0.activeLoan != nil }.count).tag(ShelfFilter.lent)
                Label("Wunschliste", systemImage: "heart")
                    .badge(items.filter(\.isWishlist).count).tag(ShelfFilter.wishlist)
                Label("Zu verkaufen", systemImage: "tag")
                    .badge(owned.filter(\.forSale).count).tag(ShelfFilter.forSale)
            }
            Section("Intelligent") {
                Label("Wertvoll (ab \(Int(valuableThreshold)) €)", systemImage: "eurosign.circle")
                    .badge(owned.filter { ($0.valueMedian ?? 0) >= valuableThreshold }.count).tag(ShelfFilter.valuable)
                Label("Ohne Preis", systemImage: "questionmark.circle")
                    .badge(owned.filter { $0.valueMedian == nil }.count).tag(ShelfFilter.noValue)
            }
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags, id: \.self) { tag in
                        Label(tag, systemImage: "number").tag(ShelfFilter.tag(tag))
                    }
                }
            }
            Section("Auswertung") {
                Label("Statistik", systemImage: "chart.bar.xaxis").tag(ShelfFilter.stats)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Regal")
    }
}
