import Foundation

/// Weitere Sammelkartenspiele: Yu-Gi-Oh! (YGOPRODeck, auch deutsch), One Piece (OPTCG API, englisch) und
/// Riftbound (Riftcodex, englisch). Alle ohne Schlüssel. Jede Karte trägt eine Kennung (Kartencode bzw. Passwort),
/// die sie viel sicherer bestimmt als der Name.
enum CardGames {
    /// nil bei Fehler, „nicht gefunden“ oder unerwarteter Antwort.
    private static func get<T: Decodable>(_ url: URL?) async -> T? {
        guard let url,
              let (data, response) = try? await LookupService.session.data(for: URLRequest(url: url, timeoutInterval: 10)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func url(_ base: String, _ query: [String: String] = [:]) -> URL? {
        query.isEmpty ? URL(string: base) : LookupService().makeURL(base, query)
    }

    private static func match(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }

    // MARK: Erkennen

    /// Sucht in den gelesenen Zeilen eines Fotos (oder in der Sucheingabe) nach einer Kartenkennung.
    static func identify(_ lines: [String]) async -> [ItemDraft] {
        let text = lines.joined(separator: "\n").uppercased()
        // One Piece: „OP01-001“, „ST01-001“, „EB01-006“, „PRB01-001“, „P-001“
        if let m = match(#"\b((?:OP|ST|EB|PRB)\d{2}-\d{3}|P-\d{3})\b"#, in: text) {
            let hits = await onePiece(code: m[1])
            if !hits.isEmpty { return hits }
        }
        // Riftbound: „OGN • 202/298“
        if let m = match(#"\b(OGN|OGS|SFD|UNL|VEN)[^A-Z0-9]{0,6}(\d{3}A?)\s*/\s*(\d{3})\b"#, in: text) {
            let hits = await riftbound(code: "\(m[1])-\(m[2])-\(m[3])".lowercased())
            if !hits.isEmpty { return hits }
        }
        // Yu-Gi-Oh!: Set-Kennung wie „LOB-DE005“
        if let m = match(#"\b([A-Z0-9]{2,5})-(DE|EN|FR|IT|PT|SP)([A-Z]{0,2}\d{2,3})\b"#, in: text) {
            let hits = await yugioh(setCode: "\(m[1])-EN\(m[3])", language: m[2].lowercased())
            if !hits.isEmpty { return hits }
        }
        // Yu-Gi-Oh!: achtstelliges Passwort unten links
        if let m = match(#"(?m)^\s*(\d{8})\b"#, in: text), let id = Int(m[1]) {
            let hits = await yugioh(id: id, language: appLanguage)
            if !hits.isEmpty { return hits }
        }
        return []
    }

    // MARK: Yu-Gi-Oh!

    private struct YGOList: Decodable {
        struct Card: Decodable {
            struct Image: Decodable { let image_url: String? }
            let id: Int
            let name: String
            let type: String?
            let desc: String?
            let card_images: [Image]?
        }
        let data: [Card]
    }
    private struct YGOSetInfo: Decodable { let id: Int; let set_name: String?; let set_code: String?; let set_rarity: String? }

    private static var appLanguage: String { Locale.current.language.languageCode?.identifier ?? "en" }

    /// Die API kennt außer Englisch nur diese Sprachen; Englisch wird ohne Parameter abgefragt.
    private static func ygo(_ query: [String: String], language: String) async -> [ItemDraft] {
        var query = query
        let translated = ["de", "fr", "it", "pt"].contains(language)
        if translated { query["language"] = language }
        let list: YGOList? = await get(url("https://db.ygoprodeck.com/api/v7/cardinfo.php", query))
        return (list?.data ?? []).prefix(12).map { c in
            var d = ItemDraft(title: c.name, kind: .card)
            d.creator = "#\(c.id)"
            d.publisher = "Yu-Gi-Oh!"
            d.genre = c.type ?? ""
            d.summary = c.desc ?? ""
            d.language = translated ? language : "en"
            d.coverURL = c.card_images?.first?.image_url.flatMap(URL.init(string:))
            d.source = "YGOPRODeck"
            return d
        }
    }

    private static func yugioh(id: Int, language: String) async -> [ItemDraft] {
        let hits = await ygo(["id": String(id)], language: language)
        return hits.isEmpty && language != "en" ? await ygo(["id": String(id)], language: "en") : hits
    }

    private static func yugioh(setCode: String, language: String) async -> [ItemDraft] {
        let info: YGOSetInfo? = await get(url("https://db.ygoprodeck.com/api/v7/cardsetsinfo.php", ["setcode": setCode]))
        guard let info else { return [] }
        return await yugioh(id: info.id, language: language).map { draft in
            var d = draft
            d.creator = [info.set_name, "#" + (info.set_code ?? setCode).replacingOccurrences(of: "-EN", with: "-\(language.uppercased())")]
                .compactMap { $0 }.joined(separator: " ")
            d.genre = [d.genre, info.set_rarity ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            return d
        }
    }

    static func yugiohByName(_ name: String) async -> [ItemDraft] {
        guard name.count >= 3 else { return [] }
        let hits = await ygo(["fname": name], language: appLanguage)
        return hits.isEmpty && appLanguage != "en" ? await ygo(["fname": name], language: "en") : hits
    }

    // MARK: One Piece

    private struct OPCard: Decodable {
        let card_name: String
        let card_set_id: String
        let set_name: String?
        let card_text: String?
        let rarity: String?
        let card_type: String?
        let card_image: String?
    }

    private static func onePieceDrafts(_ cards: [OPCard]) -> [ItemDraft] {
        cards.map { c in
            var d = ItemDraft(title: c.card_name, kind: .card)
            d.creator = [c.set_name, "#\(c.card_set_id)"].compactMap { $0 }.joined(separator: " ")
            d.publisher = "One Piece Card Game"
            d.genre = [c.card_type, c.rarity].compactMap { $0 }.joined(separator: " · ")
            d.summary = c.card_text ?? ""
            d.language = "en"
            d.coverURL = c.card_image.flatMap(URL.init(string:))
            d.source = "OPTCG"
            return d
        }
    }

    private static func onePiece(code: String) async -> [ItemDraft] {
        let area = code.hasPrefix("ST") ? "decks" : code.hasPrefix("P-") ? "promos" : "sets"
        let cards: [OPCard]? = await get(url("https://optcgapi.com/api/\(area)/card/\(code)/"))
        return Array(onePieceDrafts(cards ?? []).prefix(12))
    }

    /// Sets, Starterdecks und Promos liegen in getrennten Verzeichnissen.
    static func onePieceByName(_ name: String) async -> [ItemDraft] {
        guard name.count >= 3 else { return [] }
        func search(_ area: String) async -> [OPCard] {
            await get(url("https://optcgapi.com/api/\(area)/filtered/", ["card_name": name])) ?? []
        }
        async let sets = search("sets"), decks = search("decks"), promos = search("promos")
        let all = await sets + decks + promos
        return Array(onePieceDrafts(all).prefix(20))
    }

    // MARK: Riftbound

    private struct RiftCard: Decodable {
        struct Classification: Decodable { let type: String?; let rarity: String? }
        struct Text: Decodable { let plain: String? }
        struct CardSet: Decodable { let label: String? }
        struct Media: Decodable { let image_url: String? }
        let name: String
        let riftbound_id: String?
        let collector_number: Int?
        let classification: Classification?
        let text: Text?
        let set: CardSet?
        let media: Media?
    }
    private struct RiftList: Decodable { let items: [RiftCard] }

    private static func riftDrafts(_ cards: [RiftCard]) -> [ItemDraft] {
        cards.prefix(12).map { c in
            var d = ItemDraft(title: c.name, kind: .card)
            d.creator = [c.set?.label, c.collector_number.map { "#\($0)" }].compactMap { $0 }.joined(separator: " ")
            d.publisher = "Riftbound"
            d.genre = [c.classification?.type, c.classification?.rarity].compactMap { $0 }.joined(separator: " · ")
            d.summary = c.text?.plain ?? ""
            d.language = "en"
            d.coverURL = c.media?.image_url.flatMap(URL.init(string:))
            d.source = "Riftcodex"
            return d
        }
    }

    private static func riftbound(code: String) async -> [ItemDraft] {
        let cards: [RiftCard]? = await get(url("https://api.riftcodex.com/cards/riftbound/\(code)"))
        return riftDrafts(cards ?? [])
    }

    static func riftboundByName(_ name: String) async -> [ItemDraft] {
        guard name.count >= 3 else { return [] }
        let list: RiftList? = await get(url("https://api.riftcodex.com/cards/name", ["fuzzy": name]))
        return riftDrafts(list?.items ?? [])
    }
}
