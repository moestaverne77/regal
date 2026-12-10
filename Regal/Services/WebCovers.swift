import Foundation

private struct GoogleCSEResponse: Decodable {
    struct Item: Decodable {
        struct Img: Decodable { let thumbnailLink: String? }
        let link: String?
        let image: Img?
    }
    let items: [Item]?
}

private struct WikiResponse: Decodable {
    struct Query: Decodable { let pages: [String: Page]? }
    struct Page: Decodable {
        struct Original: Decodable { let source: String }
        let original: Original?
        let index: Int?
    }
    let query: Query?
}

private struct IGDBGame: Decodable {
    struct Cover: Decodable { let image_id: String? }
    let cover: Cover?
}

private actor TwitchToken {
    static let shared = TwitchToken()
    private var cached: (value: String, expires: Date)?

    func token(id: String, secret: String) async -> String? {
        if let cached, cached.expires > .now { return cached.value }
        var c = URLComponents(string: "https://id.twitch.tv/oauth2/token")!
        c.queryItems = [URLQueryItem(name: "client_id", value: id), URLQueryItem(name: "client_secret", value: secret),
                        URLQueryItem(name: "grant_type", value: "client_credentials")]
        var req = URLRequest(url: c.url!)
        req.httpMethod = "POST"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        struct T: Decodable { let access_token: String; let expires_in: Double }
        guard let t = try? JSONDecoder().decode(T.self, from: data) else { return nil }
        cached = (t.access_token, .now.addingTimeInterval(t.expires_in - 120))
        return t.access_token
    }
}

/// Zusätzliche Bildquellen: Google-Bildersuche (offizielle API), IGDB (Spiele), Wikipedia.
enum WebCovers {
    private static let lookup = LookupService()

    /// Entfernt Plattform und Klammern („FIFA 15 - PS3 [German Version]“ → „FIFA 15“).
    static func cleanTitle(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"[\(\[].*?[\)\]]"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)\b(ps[2-5]|playstation ?\d?|xbox( 360| one)?|wii u?|nintendo \w+|pc)\b"#,
                                   with: " ", options: .regularExpression)
        t = t.components(separatedBy: " - ").first ?? t
        return t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func suffix(for kind: MediaKind) -> String {
        switch kind {
        case .game: "Spiel Cover"
        case .boardgame: "Brettspiel Schachtel"
        case .card: "Sammelkarte"
        case .lego: "LEGO Set Box"
        case .comic: "Comic Cover"
        case .book: "Buchcover"
        case .lp, .cd: "Album Cover"
        case .dvd, .bluray: "Film Cover"
        case .other: "Cover"
        }
    }

    // MARK: Google Programmable Search (Bildersuche)

    static func google(_ q: String, _ kind: MediaKind) async -> [URL] {
        guard let key = Keychain.get("googleCSEKey"), let cx = Keychain.get("googleCSEID"),
              !key.isEmpty, !cx.isEmpty,
              let url = lookup.makeURL("https://www.googleapis.com/customsearch/v1",
                                       ["key": key, "cx": cx, "q": "\(q) \(suffix(for: kind))",
                                        "searchType": "image", "num": "6", "safe": "active"]),
              let r: GoogleCSEResponse = await lookup.fetch(url) else { return [] }
        // Originalbild zuerst, Vorschaubild als Reserve (manche Seiten sperren Direktzugriffe).
        return (r.items ?? []).flatMap { [$0.link, $0.image?.thumbnailLink] }.compactMap { $0 }.compactMap(URL.init(string:))
    }

    // MARK: IGDB (Box-Cover von Spielen)

    static func igdb(_ q: String) async -> [URL] {
        guard let id = Keychain.get("twitchClientID"), let secret = Keychain.get("twitchClientSecret"),
              !id.isEmpty, !secret.isEmpty,
              let token = await TwitchToken.shared.token(id: id, secret: secret) else { return [] }
        let term = cleanTitle(q).replacingOccurrences(of: "\"", with: "")
        guard !term.isEmpty else { return [] }
        var req = URLRequest(url: URL(string: "https://api.igdb.com/v4/games")!)
        req.httpMethod = "POST"
        req.setValue(id, forHTTPHeaderField: "Client-ID")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = Data("search \"\(term)\"; fields name,cover.image_id; limit 6;".utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let games = try? JSONDecoder().decode([IGDBGame].self, from: data) else { return [] }
        return games.compactMap { $0.cover?.image_id }
            .compactMap { URL(string: "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/\($0).jpg") }
    }

    // MARK: IGDB (Spielesuche nach Titel: Game Boy, NES, PlayStation …)

    private struct IGDBFull: Decodable {
        struct Named: Decodable { let name: String? }
        struct Company: Decodable { struct C: Decodable { let name: String? }; let company: C?; let developer: Bool?; let publisher: Bool? }
        struct Cover: Decodable { let image_id: String? }
        let name: String
        let first_release_date: Double?
        let summary: String?
        let genres: [Named]?
        let platforms: [Named]?
        let involved_companies: [Company]?
        let cover: Cover?
    }

    /// Schlagwörter im Suchtext, die eine Plattform meinen (und aus dem Titel entfernt werden).
    private static let platformHints: [(words: [String], platform: String)] = [
        (["game boy advance", "gameboy advance", "gba"], "Game Boy Advance"),
        (["game boy color", "gameboy color", "gbc"], "Game Boy Color"),
        (["game boy", "gameboy"], "Game Boy"),
        (["super nintendo", "snes"], "Super Nintendo"),
        (["nintendo 64", "n64"], "Nintendo 64"),
        (["nes"], "Nintendo Entertainment System"),
        (["nintendo ds", "nds"], "Nintendo DS"),
        (["gamecube"], "GameCube"), (["wii u"], "Wii U"), (["wii"], "Wii"),
        (["mega drive", "genesis"], "Mega Drive"), (["master system"], "Master System"),
        (["playstation 2", "ps2"], "PlayStation 2"), (["playstation 3", "ps3"], "PlayStation 3"),
        (["playstation 4", "ps4"], "PlayStation 4"), (["playstation 5", "ps5"], "PlayStation 5"),
        (["playstation", "psx", "ps1"], "PlayStation"), (["xbox"], "Xbox"), (["switch"], "Switch"),
    ]

    /// Trennt eine Plattform-Angabe („… Game Boy“) vom Titel.
    static func splitPlatform(_ raw: String) -> (term: String, hint: String?) {
        var term = raw.lowercased()
        var hint: String?
        for (words, platform) in platformHints {
            if let w = words.first(where: { term.range(of: "\\b\(NSRegularExpression.escapedPattern(for: $0))\\b", options: .regularExpression) != nil }) {
                hint = platform
                term = term.replacingOccurrences(of: "\\b\(NSRegularExpression.escapedPattern(for: w))\\b", with: " ", options: .regularExpression)
                break
            }
        }
        term = term.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces)
        if term.isEmpty { term = raw }
        return (term, hint)
    }

    /// Spiele per Titel (optional mit Plattform, z. B. „Tetris Game Boy“). Braucht den IGDB-Zugang aus den Einstellungen.
    static func igdbGames(_ raw: String) async -> [ItemDraft] {
        guard let id = Keychain.get("twitchClientID"), let secret = Keychain.get("twitchClientSecret"),
              !id.isEmpty, !secret.isEmpty,
              let token = await TwitchToken.shared.token(id: id, secret: secret) else { return [] }
        let (term, hint) = splitPlatform(raw)
        var req = URLRequest(url: URL(string: "https://api.igdb.com/v4/games")!)
        req.httpMethod = "POST"
        req.setValue(id, forHTTPHeaderField: "Client-ID")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = Data(("search \"\(term)\"; fields name,first_release_date,summary,genres.name,platforms.name,"
                             + "involved_companies.company.name,involved_companies.developer,involved_companies.publisher,cover.image_id;"
                             + " limit 20;").utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let games = try? JSONDecoder().decode([IGDBFull].self, from: data) else { return [] }

        func onHint(_ g: IGDBFull) -> Bool {
            guard let hint else { return false }
            return (g.platforms ?? []).contains { ($0.name ?? "").localizedCaseInsensitiveContains(hint) }
        }
        let ordered = hint == nil ? games : games.filter(onHint) + games.filter { !onHint($0) }
        return ordered.prefix(10).map { g in
            var d = ItemDraft(title: g.name, kind: .game)
            d.creator = g.involved_companies?.first { $0.developer == true }?.company?.name ?? ""
            d.publisher = g.involved_companies?.first { $0.publisher == true }?.company?.name ?? ""
            d.genre = (g.genres ?? []).compactMap(\.name).prefix(2).joined(separator: " / ")
            d.year = g.first_release_date.map { Calendar(identifier: .gregorian).component(.year, from: Date(timeIntervalSince1970: $0)) }
            d.summary = g.summary ?? ""
            if let img = g.cover?.image_id {
                d.coverURL = URL(string: "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/\(img).jpg")
            }
            let platforms = (g.platforms ?? []).compactMap(\.name)
            d.source = "IGDB" + (platforms.isEmpty ? "" : " · " + platforms.prefix(3).joined(separator: ", "))
            return d
        }
    }

    // MARK: RAWG (zweite Spielequelle; kostenloser Schlüssel, Rückverweis auf rawg.io erforderlich)

    private struct RAWGResponse: Decodable {
        struct Game: Decodable {
            struct P: Decodable { struct Inner: Decodable { let name: String? }; let platform: Inner? }
            struct G: Decodable { let name: String? }
            let name: String
            let released: String?
            let platforms: [P]?
            let genres: [G]?
        }
        let results: [Game]?
    }

    static func rawgGames(_ raw: String) async -> [ItemDraft] {
        guard let key = Keychain.get("rawgKey"), !key.isEmpty else { return [] }
        let (term, hint) = splitPlatform(raw)
        guard let url = lookup.makeURL("https://api.rawg.io/api/games",
                                       ["key": key, "search": term, "search_precise": "true", "page_size": "15"]),
              let r: RAWGResponse = await lookup.fetch(url) else { return [] }
        let games = r.results ?? []
        func onHint(_ g: RAWGResponse.Game) -> Bool {
            guard let hint else { return false }
            return (g.platforms ?? []).contains { ($0.platform?.name ?? "").localizedCaseInsensitiveContains(hint) }
        }
        let ordered = hint == nil ? games : games.filter(onHint) + games.filter { !onHint($0) }
        return ordered.prefix(10).map { g in
            var d = ItemDraft(title: g.name, kind: .game)
            d.genre = (g.genres ?? []).compactMap(\.name).prefix(2).joined(separator: " / ")
            d.year = g.released.flatMap { Int($0.prefix(4)) }
            let platforms = (g.platforms ?? []).compactMap { $0.platform?.name }
            d.source = "RAWG" + (platforms.isEmpty ? "" : " · " + platforms.prefix(3).joined(separator: ", "))
            return d    // RAWG liefert nur Screenshots als Bild; das Cover kommt aus den Cover-Quellen
        }
    }

    // MARK: Wikipedia (ohne Schlüssel; liefert oft das Cover aus dem Artikel)

    static func wikipedia(_ q: String, _ kind: MediaKind) async -> [URL] {
        let hint: String
        switch kind {
        case .game: hint = "video game"
        case .boardgame: hint = "board game"
        case .card: hint = "trading card"
        case .lego: hint = "LEGO set"
        case .comic: hint = "comic"
        case .lp, .cd: hint = "album"
        case .dvd, .bluray: hint = "film"
        case .book: hint = "novel"
        case .other: hint = ""
        }
        let term = "\(cleanTitle(q)) \(hint)".trimmingCharacters(in: .whitespaces)
        var urls: [URL] = []
        for lang in ["en", "de"] {
            guard let url = lookup.makeURL("https://\(lang).wikipedia.org/w/api.php",
                                           ["action": "query", "generator": "search", "gsrsearch": term, "gsrlimit": "3",
                                            "prop": "pageimages", "piprop": "original", "format": "json"]),
                  let r: WikiResponse = await lookup.fetch(url) else { continue }
            let pages = (r.query?.pages ?? [:]).values.sorted { ($0.index ?? 99) < ($1.index ?? 99) }
            urls += pages.compactMap { $0.original?.source }
                .filter { !$0.lowercased().hasSuffix(".svg") }
                .compactMap(URL.init(string:))
        }
        return urls
    }
}
