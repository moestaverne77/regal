import Foundation

/// Was sich aus einer Produktseite lesen lässt (Titel, Bild, Strichcode, Preis …).
struct PageInfo: Identifiable {
    let id = UUID()
    var draft: ItemDraft
    var price: Double?
    var url: URL
    var imageURL: URL?
}

/// Liest Artikeldaten aus einer Detailseite: zuerst strukturierte Daten (JSON-LD, schema.org), danach Open-Graph-Angaben.
/// Funktioniert mit den meisten Shops und Marktplätzen; Seiten, die Programme aussperren, lassen sich über die
/// Browser-Vorschau („Zur Wunschliste“) übernehmen, weil sie dort wie in einem normalen Browser geladen werden.
enum PageImport {
    static func fetch(_ url: URL) async throws -> PageInfo {
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        req.setValue("de-DE,de;q=0.9,en;q=0.6", forHTTPHeaderField: "Accept-Language")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw ListingFailure(code == 403 || code == 429 || code == 503
                                 ? String(localized: "Die Seite lässt keine Abfrage durch Programme zu (Code \(code)). Öffne sie in der Browser-Vorschau und nimm sie dort mit „Zur Wunschliste“ auf.")
                                 : String(localized: "Die Seite antwortete mit Fehler \(code)."))
        }
        let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        return parse(html: html, url: resp.url ?? url)
    }

    // MARK: Auswerten

    static func parse(html: String, url: URL) -> PageInfo {
        var nodes: [[String: Any]] = []
        for block in matches(#"<script[^>]*type=["']application/ld\+json["'][^>]*>(.*?)</script>"#, in: html) {
            if let d = block.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: d) { collect(json, into: &nodes) }
        }
        let productTypes: Set<String> = ["Product", "Book", "MusicAlbum", "Movie", "VideoGame", "Game", "BoardGame", "ProductGroup",
                                         "IndividualProduct", "MusicRecording", "Audiobook", "CreativeWork", "TVSeries"]
        let node = nodes.first { n in types(of: n).contains { productTypes.contains($0) } } ?? [:]

        var title = text(node["name"]) ?? meta("og:title", in: html) ?? tagTitle(html) ?? url.host ?? String(localized: "Unbenannt")
        title = decode(title)
        if let cut = title.range(of: " | ") { title = String(title[..<cut.lowerBound]) }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)

        var creator = names(node["author"]) ?? names(node["byArtist"]) ?? names(node["director"]) ?? names(node["brand"]) ?? ""
        creator = decode(creator)
        let desc = decode(text(node["description"]) ?? meta("og:description", in: html) ?? "")
        let publisher = decode(names(node["publisher"]) ?? "")
        let code = (["isbn", "gtin13", "gtin", "gtin14", "gtin12", "gtin8", "ean"].compactMap { text(node[$0]) }
                    .map { $0.filter(\.isNumber) }.first { $0.count >= 8 }) ?? ""
        var year: Int?
        if let d = text(node["datePublished"]) ?? text(node["releaseDate"]) ?? text(node["copyrightYear"]),
           let y = Int(d.prefix(4)), y > 1000 { year = y }
        let pages = Int(text(node["numberOfPages"]) ?? "")
        let imageString = firstString(node["image"]) ?? meta("og:image", in: html)
        let imageURL = imageString.flatMap { URL(string: decode($0), relativeTo: url)?.absoluteURL }
        let price = priceValue(node["offers"]) ?? Double((meta("product:price:amount", in: html) ?? meta("og:price:amount", in: html) ?? "")
            .replacingOccurrences(of: ",", with: "."))

        var draft = ItemDraft(title: title, kind: guessKind(node: node, title: title, desc: desc, url: url, code: code))
        draft.creator = creator
        draft.publisher = publisher
        draft.summary = String(desc.prefix(600))
        draft.barcode = code
        draft.year = year
        draft.pageCount = pages
        draft.coverURL = imageURL
        draft.source = url.host ?? ""
        return PageInfo(draft: draft, price: price, url: url, imageURL: imageURL)
    }

    /// Ergänzt Lücken über die Kataloge (nur wenn die Seite einen Strichcode lieferte).
    static func enrich(_ info: PageInfo) async -> PageInfo {
        var info = info
        let code = info.draft.barcode
        guard !code.isEmpty, let hit = await LookupService().search(code, kind: nil).first else { return info }
        var d = info.draft
        if d.creator.isEmpty { d.creator = hit.creator }
        if d.genre.isEmpty { d.genre = hit.genre }
        if d.publisher.isEmpty { d.publisher = hit.publisher }
        if d.year == nil { d.year = hit.year }
        if d.pageCount == nil { d.pageCount = hit.pageCount }
        if d.summary.isEmpty { d.summary = hit.summary }
        if d.discogsID == nil { d.discogsID = hit.discogsID }
        if d.coverURL == nil { d.coverURL = hit.coverURL }
        info.draft = d
        return info
    }

    // MARK: Hilfen

    private static func guessKind(node: [String: Any], title: String, desc: String, url: URL, code: String) -> MediaKind {
        let t = types(of: node)
        let host = url.host?.lowercased() ?? ""
        let hay = (title + " " + desc + " " + url.absoluteString).lowercased()
        if t.contains("Book") || t.contains("Audiobook") || ["booklooker", "zvab", "buchfreund", "thalia", "hugendubel", "bücher.de", "buecher.de"].contains(where: host.contains) { return .book }
        if host.contains("boardgamegeek") || hay.contains("brettspiel") || hay.contains("gesellschaftsspiel") { return .boardgame }
        if hay.contains("blu-ray") || hay.contains("bluray") { return .bluray }
        if hay.contains("dvd") { return .dvd }
        if t.contains("VideoGame") || ["playstation", "nintendo", "xbox", "game boy", "gameboy", "pc-spiel", "switch"].contains(where: hay.contains) { return .game }
        if hay.contains("vinyl") || hay.contains(" lp") || hay.contains("schallplatte") || host.contains("discogs") { return .lp }
        if t.contains("MusicAlbum") || t.contains("MusicRecording") || hay.contains(" cd") || hay.contains("audio-cd") { return .cd }
        if code.hasPrefix("978") || code.hasPrefix("979") { return .book }
        return .other
    }

    private static func collect(_ any: Any, into out: inout [[String: Any]]) {
        if let arr = any as? [Any] { arr.forEach { collect($0, into: &out) } }
        else if let d = any as? [String: Any] {
            out.append(d)
            if let g = d["@graph"] { collect(g, into: &out) }
            if let m = d["mainEntity"] { collect(m, into: &out) }
        }
    }

    private static func types(of n: [String: Any]) -> [String] {
        if let s = n["@type"] as? String { return [s] }
        return (n["@type"] as? [String]) ?? []
    }

    private static func text(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s.isEmpty ? nil : s
        case let n as NSNumber: return n.stringValue
        case let d as [String: Any]: return text(d["name"]) ?? text(d["@value"])
        case let a as [Any]: return a.compactMap { text($0) }.first
        default: return nil
        }
    }

    private static func names(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s.isEmpty ? nil : s
        case let d as [String: Any]: return text(d["name"])
        case let a as [Any]:
            let list = a.compactMap { names($0) }
            return list.isEmpty ? nil : list.joined(separator: ", ")
        default: return nil
        }
    }

    private static func firstString(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s.isEmpty ? nil : s
        case let d as [String: Any]: return firstString(d["url"]) ?? firstString(d["contentUrl"])
        case let a as [Any]: return a.compactMap { firstString($0) }.first
        default: return nil
        }
    }

    private static func priceValue(_ v: Any?) -> Double? {
        switch v {
        case let d as [String: Any]:
            for key in ["price", "lowPrice"] {
                if let s = text(d[key]), let p = Double(s.replacingOccurrences(of: ",", with: ".")) { return p }
            }
            return priceValue(d["offers"])
        case let a as [Any]: return a.compactMap { priceValue($0) }.min()
        default: return nil
        }
    }

    private static func matches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil
        }
    }

    private static func meta(_ key: String, in html: String) -> String? {
        let k = NSRegularExpression.escapedPattern(for: key)
        let a = #"<meta[^>]+(?:property|name)=["']"# + k + #"["'][^>]*content=["']([^"']*)["']"#
        let b = #"<meta[^>]+content=["']([^"']*)["'][^>]*(?:property|name)=["']"# + k + #"["']"#
        return (matches(a, in: html).first ?? matches(b, in: html).first).flatMap { $0.isEmpty ? nil : decode($0) }
    }

    private static func tagTitle(_ html: String) -> String? { matches(#"<title[^>]*>(.*?)</title>"#, in: html).first.map(decode) }

    private static func decode(_ s: String) -> String {
        var t = s
        for (a, b) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Prüft den Preis auf der gespeicherten Fundstelle eines Wunschlisten-Artikels.
enum WishPrice {
    /// Liefert eine kurze Meldung (nil = alles gut).
    @MainActor
    static func check(_ item: Item) async -> String? {
        guard let url = URL(string: item.sourceURL), url.host != nil else { return String(localized: "Keine gültige Fundstelle.") }
        do {
            let info = try await PageImport.fetch(url)
            guard let p = info.price else { return String(localized: "Auf der Seite ist kein Preis zu erkennen.") }
            item.foundPrice = p
            item.foundPriceAt = .now
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
