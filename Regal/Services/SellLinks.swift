import Foundation

/// Vergleichslinks mit vorausgefüllter Suche (ISBN/EAN, sonst Titel und Autor).
enum SellLinks {
    struct Link: Identifiable {
        let name: String, note: String, symbol: String, url: URL
        var id: String { name }
    }

    /// Suchtext für Kleinanzeigen: Private schreiben selten die ISBN/EAN in den durchsuchten Teil,
    /// finden lässt sich ein Angebot über den Titel. Lange Untertitel („Titel: Untertitel“) werden abgeschnitten,
    /// sonst passt kein Angebot mehr. Ohne Titel bleibt die Nummer.
    static func adSearch(_ item: Item) -> String {
        var t = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [":", " – ", " - ", " — ", "(", "["] {
            if let r = t.range(of: sep), r.lowerBound > t.startIndex { t = String(t[..<r.lowerBound]) }
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? item.barcode.trimmingCharacters(in: .whitespaces) : t
    }

    /// Zum Anhören: Streaming für LPs und CDs, Hörbuch für Bücher. Nur im Menü „Online suchen“, nicht in der Verkaufssuche.
    static func listen(for item: Item) -> [Link] {
        let text = [item.title, item.creator].filter { !$0.isEmpty }.joined(separator: " ")
            .replacingOccurrences(of: "/", with: " ").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let q = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        func link(_ name: String, _ note: String, _ symbol: String, _ s: String) -> Link? {
            URL(string: s).map { Link(name: name, note: note, symbol: symbol, url: $0) }
        }
        switch item.kind {
        case .lp, .cd:
            return [link("Spotify", String(localized: "Anhören bei Spotify"), "music.note", "https://open.spotify.com/search/\(q)"),
                    link("Apple Music", String(localized: "Anhören bei Apple Music"), "music.note", "https://music.apple.com/de/search?term=\(q)"),
                    link("Amazon Music", String(localized: "Anhören bei Amazon Music"), "music.note", "https://music.amazon.de/search/\(q)")].compactMap { $0 }
        case .book:
            return [link("Audible", String(localized: "Hörbuch bei Audible"), "headphones", "https://www.audible.de/search?keywords=\(q)")].compactMap { $0 }
        default:
            return []
        }
    }

    static func all(for item: Item) -> [Link] {
        let text = "\(item.title) \(item.creator)".trimmingCharacters(in: .whitespaces)
        let code = item.barcode.trimmingCharacters(in: .whitespaces)
        let key = code.isEmpty ? text : code
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }
        func link(_ name: String, _ note: String, _ symbol: String, _ s: String) -> Link? {
            URL(string: s).map { Link(name: name, note: note, symbol: symbol, url: $0) }
        }
        var l: [Link?] = []
        switch item.kind {
        case .book:
            l += [link("momox", String(localized: "Ankauf zum Festpreis – Barcode eingeben, sofort Preis"), "shippingbox", "https://www.momox.de/verkaufen/"),
                  link("rebuy", String(localized: "Ankauf zum Festpreis"), "shippingbox", "https://www.rebuy.de/verkaufen/suchen?q=\(enc(key))")]
        case .cd, .lp, .dvd, .bluray, .game:
            l += [link("rebuy", String(localized: "Ankauf zum Festpreis"), "shippingbox", "https://www.rebuy.de/verkaufen/suchen?q=\(enc(key))"),
                  link("momox", String(localized: "Ankauf zum Festpreis"), "shippingbox", "https://www.momox.de/verkaufen/")]
        default: break
        }
        if [.book, .cd, .lp, .dvd, .bluray, .game].contains(item.kind) {
            l += [link("medimops", String(localized: "Gebrauchtshop: zeigt, wofür andere dasselbe verkaufen (Orientierung für deinen Preis)"), "tag",
                       "https://www.medimops.de/produkte-C0/?fcIsSearch=1&searchparam=\(enc(key))")]
        }
        l += [link(String(localized: "eBay – verkaufte Artikel"), String(localized: "Was andere wirklich bezahlt haben"), "checkmark.seal",
                   "https://www.ebay.de/sch/i.html?_nkw=\(enc(key))&LH_Sold=1&LH_Complete=1"),
              link(String(localized: "eBay – aktuelle Angebote"), String(localized: "Konkurrenz und Startpreise"), "cart",
                   "https://www.ebay.de/sch/i.html?_nkw=\(enc(key))"),
              link("Kleinanzeigen", String(localized: "Privat, ohne Gebühren, Abholung möglich"), "megaphone",
                   "https://www.kleinanzeigen.de/s-suchanfrage.html?keywords=\(enc(adSearch(item)))"),
              link("Amazon Marketplace", String(localized: "Gebrauchtpreise der Händler"), "shippingbox.circle",
                   "https://www.amazon.de/s?k=\(enc(key))")]
        if item.kind == .book {
            l += [link("Booklooker", String(localized: "Bücher-Marktplatz"), "books.vertical",
                       "https://www.booklooker.de/B%C3%BCcher/Angebote/\(code.isEmpty ? "titel=\(enc(item.title))" : "isbn=\(enc(code))")"),
                  link("ZVAB", String(localized: "Antiquariat, gut für Älteres und Seltenes"), "book.closed",
                       "https://www.zvab.com/servlet/SearchResults?\(code.isEmpty ? "tn=\(enc(item.title))" : "isbn=\(enc(code))")")]
        }
        if item.kind == .lp || item.kind == .cd {
            l += [link(String(localized: "Discogs Marktplatz"), String(localized: "Für Platten und CDs oft der beste Preis"), "opticaldisc",
                       "https://www.discogs.com/sell/list?q=\(enc(key))")]
        }
        return l.compactMap { $0 }
    }
}
