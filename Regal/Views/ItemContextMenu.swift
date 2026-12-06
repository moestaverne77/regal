import AppKit
import SwiftUI

/// Kontextmenü für einen oder mehrere Artikel (Regal und Liste).
struct ItemContextMenu: View {
    let targets: [Item]
    var onLend: (Item) -> Void
    var onFindCover: (Item) -> Void
    var onDelete: ([Item]) -> Void

    private var allWishlist: Bool { targets.allSatisfy(\.isWishlist) }

    var body: some View {
        if targets.count == 1, let item = targets.first {
            if item.activeLoan == nil {
                Button("Verleihen …", systemImage: "person.crop.circle.badge.plus") { onLend(item) }
            } else {
                Button("Als zurückgegeben markieren", systemImage: "arrow.uturn.backward") { item.activeLoan?.markReturned() }
            }
            Button("Cover suchen …", systemImage: "photo.badge.magnifyingglass") { onFindCover(item) }
            Button("Inserat vorbereiten …", systemImage: "square.and.arrow.up") { SellRouter.shared.listing = item }
            Button(item.isSold ? "Verkauf bearbeiten …" : "Als verkauft eintragen …", systemImage: "eurosign.circle") { SellRouter.shared.sold = item }
            Menu("Online suchen", systemImage: "globe") {
                ForEach(SellLinks.all(for: item)) { link in
                    Button(link.name, systemImage: link.symbol) { WebPreview.shared.open(link.url, title: link.name, item: item) }
                }
            }
        } else {
            Button("Fehlende Cover automatisch suchen", systemImage: "photo.badge.magnifyingglass") {
                Task { _ = await WorkTracker.shared.enrich(targets) }
            }
        }
        Menu("Typ ändern", systemImage: "square.grid.2x2") {
            ForEach(MediaKind.allCases) { kind in
                Button(kind.singular, systemImage: kind.symbol) { targets.forEach { $0.kind = kind } }
            }
        }
        Menu("Status setzen", systemImage: "bookmark") {
            ForEach(ReadStatus.allCases) { st in
                Button(targets.count == 1 ? st.label(for: targets[0].kind) : st.label(for: .other).replacingOccurrences(of: "Offen", with: "Noch offen")) {
                    targets.forEach { $0.apply(status: st) }
                }
            }
        }
        Button("Reihe aus Titel erkennen", systemImage: "wand.and.stars") {
            SeriesInfo.detect(in: targets, overwrite: true)
        }
        if targets.contains(where: \.isBorrowed) {
            Button("In Besitz übernehmen", systemImage: "checkmark.circle") { targets.forEach { $0.isBorrowed = false } }
        }
        Button(allWishlist ? "In Besitz übernehmen" : "Auf die Wunschliste", systemImage: "heart") {
            let target = !allWishlist
            targets.forEach { $0.isWishlist = target }
        }
        Button("Wert aktualisieren", systemImage: "eurosign.circle") {
            Task { await WorkTracker.shared.refreshValues(targets) }
        }
        Divider()
        Button(targets.count > 1 ? "\(targets.count) Artikel entfernen …" : "Entfernen …", systemImage: "trash", role: .destructive) {
            onDelete(targets)
        }
    }
}
