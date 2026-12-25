import SwiftUI

/// Ansichten der iOS-App (entspricht der Seitenleiste am Mac).
enum IOSFilter: Hashable {
    case all, kind(MediaKind), lent, borrowed, wishlist, forSale, sold, valuable, noValue
    case tag(String), series(String), readStatus(ReadStatus), smart(String)
    case stats, recommendations, hitFinder, reports, settings, trash, ebayOnline, friends

    static let valuableThreshold = 20.0

    /// Artikel dieser Ansicht (ohne Suche und Sortierung).
    func items(from all: [Item], shelves: [SmartShelf]) -> [Item] {
        let owned = all.filter(\.isOwned)
        switch self {
        case .all: return owned
        case .kind(let k): return owned.filter { $0.kind == k }
        case .lent: return owned.filter { $0.activeLoan != nil }
        case .borrowed: return all.filter(\.isBorrowed)
        case .wishlist: return all.filter(\.isWishlist)
        case .forSale: return owned.filter(\.forSale)
        case .sold: return all.filter(\.isSold)
        case .valuable: return owned.filter { ($0.valueMedian ?? 0) >= Self.valuableThreshold }
        case .noValue: return owned.filter { $0.valueMedian == nil }
        case .tag(let t): return owned.filter { $0.tags.contains(t) }
        case .series(let name): return all.filter { SeriesInfo.same($0.series, name) && !$0.isSold && !$0.isBorrowed }
        case .readStatus(let st): return owned.filter { $0.status == st }
        case .smart(let uid):
            guard let shelf = shelves.first(where: { $0.uid == uid }) else { return [] }
            return owned.filter(shelf.matches)
        case .stats, .recommendations, .hitFinder, .reports, .settings, .ebayOnline, .friends: return []
        case .trash: return all.filter(\.isTrashed)
        }
    }

    func title(shelves: [SmartShelf]) -> String {
        switch self {
        case .all: String(localized: "Alle Artikel")
        case .kind(let k): k.title
        case .lent: String(localized: "Verleihen")
        case .borrowed: String(localized: "Ausgeliehen")
        case .wishlist: String(localized: "Wunschliste")
        case .forSale: String(localized: "Zu verkaufen")
        case .sold: String(localized: "Verkauft")
        case .valuable: String(localized: "Wertvoll")
        case .noValue: String(localized: "Ohne Preis")
        case .tag(let t): t
        case .series(let s): s
        case .readStatus(let st):
            switch st {
            case .backlog: String(localized: "Noch offen")
            case .inProgress: String(localized: "Gerade in Benutzung")
            case .done: String(localized: "Erledigt")
            default: String(localized: "Ohne Status")
            }
        case .smart(let uid): shelves.first { $0.uid == uid }?.name ?? String(localized: "Regal")
        case .stats: String(localized: "Statistik")
        case .recommendations: String(localized: "Empfehlungen")
        case .hitFinder: String(localized: "Hit-Finder")
        case .reports: String(localized: "Berichte und Etiketten")
        case .settings: String(localized: "Einstellungen")
        case .trash: String(localized: "Papierkorb")
        case .ebayOnline: String(localized: "Bei eBay online")
        case .friends: String(localized: "Freunde")
        }
    }
}
