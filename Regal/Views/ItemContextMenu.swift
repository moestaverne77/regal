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
        if targets.allSatisfy(\.isTrashed) {
            Button("Wiederherstellen", systemImage: "arrow.uturn.backward") { ItemUndo.shared.change(String(localized: "Wiederherstellen"), targets) { targets.forEach { $0.restoreFromTrash() } } }
            Divider()
            Button("Endgültig löschen …", systemImage: "trash", role: .destructive) { onDelete(targets) }
        } else if targets.count == 1, let item = targets.first {
            if item.activeLoan == nil {
                Button("Verleihen …", systemImage: "person.crop.circle.badge.plus") { onLend(item) }
            } else {
                Button("Als zurückgegeben markieren", systemImage: "arrow.uturn.backward") { if let loan = item.activeLoan { ItemUndo.shared.markReturned(loan) } }
            }
            Button("Cover suchen …", systemImage: "photo.badge.magnifyingglass") { onFindCover(item) }
            Button("Inserat vorbereiten …", systemImage: "square.and.arrow.up") { SellRouter.shared.listing = item }
            Button(item.isSold ? String(localized: "Verkauf bearbeiten …") : String(localized: "Als verkauft eintragen …"), systemImage: "eurosign.circle") { SellRouter.shared.sold = item }
            Menu("Online suchen", systemImage: "globe") {
                ForEach(SellLinks.all(for: item)) { link in
                    Button(link.name, systemImage: link.symbol) { WebPreview.shared.open(link.url, title: link.name, item: item) }
                }
                let listen = SellLinks.listen(for: item)
                if !listen.isEmpty {
                    Divider()
                    ForEach(listen) { link in
                        Button(link.name, systemImage: link.symbol) {
                            // Spotify zeigt im Web-Fenster keine Suche an: ist die App da, öffnet die Suche dort.
                            if link.name == "Spotify", let app = URL(string: "spotify:search:" + (link.url.absoluteString.components(separatedBy: "/search/").last ?? "")),
                               NSWorkspace.shared.urlForApplication(toOpen: app) != nil {
                                NSWorkspace.shared.open(app)
                            } else {
                                WebPreview.shared.open(link.url, title: link.name, item: item)
                            }
                        }
                    }
                }
            }
        } else {
            Button("Fehlende Cover automatisch suchen", systemImage: "photo.badge.magnifyingglass") {
                Task { _ = await WorkTracker.shared.enrich(targets) }
            }
        }
        if !targets.contains(where: \.isTrashed) {
            Button(targets.count > 1 ? String(localized: "\(targets.count) Artikel senden …") : String(localized: "Senden …"), systemImage: "paperplane") {
                ItemSender.send(targets)
            }
        }
        if targets.allSatisfy({ $0.isOwned && !$0.isSold }) {
            Button("Verkaufen", systemImage: "tag") { SellRouter.shared.sell(targets) }
        }
        if targets.count > 1, targets.allSatisfy(\.isOwned) {
            Button("Als Paket verkaufen …", systemImage: "shippingbox") { SellRouter.shared.bundle = ItemBundle(items: targets) }
        }
        Menu("Typ ändern", systemImage: "square.grid.2x2") {
            ForEach(MediaKind.allCases) { kind in
                Button(kind.singular, systemImage: kind.symbol) { ItemUndo.shared.change(String(localized: "Typ ändern"), targets) { targets.forEach { $0.kind = kind } } }
            }
        }
        Menu("Status setzen", systemImage: "bookmark") {
            ForEach(ReadStatus.allCases) { st in
                Button(targets.count == 1 ? st.label(for: targets[0].kind) : st.label(for: .other).replacingOccurrences(of: String(localized: "Offen"), with: String(localized: "Noch offen"))) {
                    ItemUndo.shared.change(String(localized: "Status ändern"), targets) { targets.forEach { $0.apply(status: st) } }
                }
            }
        }
        Button("Reihe aus Titel erkennen", systemImage: "wand.and.stars") {
            ItemUndo.shared.change(String(localized: "Reihe erkennen"), targets) { SeriesInfo.detect(in: targets, overwrite: true) }
        }
        if targets.contains(where: \.isBorrowed) {
            Button("In Besitz übernehmen", systemImage: "checkmark.circle") { ItemUndo.shared.change(String(localized: "In Besitz übernehmen"), targets) { targets.forEach { $0.isBorrowed = false } } }
        }
        Button(allWishlist ? String(localized: "In Besitz übernehmen") : String(localized: "Auf die Wunschliste"), systemImage: "heart") {
            let target = !allWishlist
            ItemUndo.shared.change(String(localized: "Wunschliste ändern"), targets) { targets.forEach { $0.isWishlist = target } }
        }
        Button("Wert aktualisieren", systemImage: "eurosign.circle") {
            Task { await WorkTracker.shared.refreshValues(targets) }
        }
        Divider()
        Button(targets.count > 1 ? String(localized: "\(targets.count) Artikel in den Papierkorb legen …") : String(localized: "In den Papierkorb legen …"), systemImage: "trash", role: .destructive) {
            onDelete(targets)
        }
    }
}
