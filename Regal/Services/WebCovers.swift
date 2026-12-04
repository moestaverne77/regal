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

    // MARK: Wikipedia (ohne Schlüssel; liefert oft das Cover aus dem Artikel)

    static func wikipedia(_ q: String, _ kind: MediaKind) async -> [URL] {
        let hint: String
        switch kind {
        case .game: hint = "video game"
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
