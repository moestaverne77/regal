import Foundation

/// Weitere Kataloge: TMDB (Filme), Scryfall und Pokémon TCG (Sammelkarten), Rebrickable (LEGO), Comic Vine (Comics).
/// Alle liefern nur Vorschläge (ItemDraft); gespeichert wird erst, wenn der Nutzer einen Treffer übernimmt.
enum Catalogs {
    private static let lookup = LookupService()

    /// Hinweis, wenn für den gewählten Typ ein nötiger Schlüssel fehlt (sonst bliebe die Suche still leer).
    static func missingKeyHint(for kind: MediaKind?) -> String? {
        func missing(_ k: String) -> Bool { (Keychain.get(k) ?? "").isEmpty }
        switch kind {
        case .lego? where missing("rebrickableKey"):
            return String(localized: "Für LEGO-Sets braucht Regal einen kostenlosen Rebrickable-Schlüssel (Einstellungen › Zugänge). Ohne ihn gibt es keine Treffer.")
        case .comic? where missing("comicVineKey"):
            return String(localized: "Für Comic-Hefte nutzt Regal Comic Vine mit einem kostenlosen Schlüssel (Einstellungen › Zugänge); ohne ihn kommen nur Treffer aus Google Books.")
        default: return nil
        }
    }

    /// Wie LookupService.fetch, aber mit eigenen Kopfzeilen (Scryfall, Rebrickable, Pokémon TCG).
    private static func get<T: Decodable>(_ url: URL, headers: [String: String] = [:], timeout: TimeInterval = 15) async -> T? {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        // Pokémon TCG antwortet oft mit 502/503: einmal wiederholen.
        for attempt in 0..<2 {
            if let (data, resp) = try? await LookupService.session.data(for: req), let code = (resp as? HTTPURLResponse)?.statusCode {
                if code == 200 { return try? JSONDecoder().decode(T.self, from: data) }
                if code < 500 { return nil }
            }
            if attempt == 0 { try? await Task.sleep(for: .milliseconds(400)) }
        }
        return nil
    }

    // MARK: TMDB (Filme; kostenloser Schlüssel, Rückverweis auf TMDB erforderlich)

    private struct TMDBSearch: Decodable {
        struct Movie: Decodable {
            let id: Int
            let title: String
            let release_date: String?
            let overview: String?
            let poster_path: String?
            let genre_ids: [Int]?
            let original_language: String?
        }
        let results: [Movie]?
    }
    private struct TMDBCredits: Decodable {
        struct Crew: Decodable { let job: String?; let name: String? }
        let crew: [Crew]?
    }

    private static let tmdbGenres: [Int: String] = [
        28: "Action", 12: "Abenteuer", 16: "Animation", 35: "Komödie", 80: "Krimi", 99: "Dokumentarfilm", 18: "Drama",
        10751: "Familie", 14: "Fantasy", 36: "Historie", 27: "Horror", 10402: "Musik", 9648: "Mystery", 10749: "Liebesfilm",
        878: "Science Fiction", 10770: "TV-Film", 53: "Thriller", 10752: "Kriegsfilm", 37: "Western"
    ]

    /// Filme per Titel. Regie wird für die ersten Treffer nachgeladen.
    static func tmdb(_ raw: String, kind: MediaKind?) async -> [ItemDraft] {
        guard let key = Keychain.get("tmdbKey"), !key.isEmpty else { return [] }
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty,
              let url = lookup.makeURL("https://api.themoviedb.org/3/search/movie",
                                       ["api_key": key, "query": q, "language": "de-DE", "include_adult": "false"]),
              let r: TMDBSearch = await lookup.fetch(url) else { return [] }
        let movies = Array((r.results ?? []).prefix(8))
        var directors: [Int: String] = [:]
        await withTaskGroup(of: (Int, String?).self) { group in
            for m in movies.prefix(5) {
                group.addTask {
                    guard let u = lookup.makeURL("https://api.themoviedb.org/3/movie/\(m.id)/credits", ["api_key": key]),
                          let c: TMDBCredits = await lookup.fetch(u) else { return (m.id, nil) }
                    return (m.id, c.crew?.first { $0.job == "Director" }?.name)
                }
            }
            for await (id, name) in group { if let name { directors[id] = name } }
        }
        return movies.map { m in
            var d = ItemDraft(title: m.title, kind: kind == .bluray ? .bluray : .dvd)
            d.creator = directors[m.id] ?? ""
            d.year = m.release_date.flatMap { Int($0.prefix(4)) }
            d.summary = m.overview ?? ""
            d.genre = (m.genre_ids ?? []).compactMap { tmdbGenres[$0] }.prefix(2).joined(separator: " / ")
            d.language = Languages.normalize(m.original_language ?? "")
            d.coverURL = m.poster_path.flatMap { URL(string: "https://image.tmdb.org/t/p/w780\($0)") }
            d.source = "TMDB"
            return d
        }
    }

    /// Ergänzt einen Treffer aus der Strichcode-Suche (nur Titel bekannt) um Regie, Jahr, Inhalt und Poster.
    static func enrichFilm(_ draft: ItemDraft) async -> ItemDraft {
        guard draft.kind == .dvd || draft.kind == .bluray, Keychain.get("tmdbKey")?.isEmpty == false else { return draft }
        var t = WebCovers.cleanTitle(draft.title)
        t = t.replacingOccurrences(of: #"(?i)\b(dvd|blu-?ray|bd|steelbook|uncut|special edition|collector'?s edition|digibook)\b"#,
                                   with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let hit = await tmdb(t, kind: draft.kind).first else { return draft }
        var d = draft
        if d.creator.isEmpty { d.creator = hit.creator }
        if d.year == nil { d.year = hit.year }
        if d.summary.isEmpty { d.summary = hit.summary }
        if d.genre.isEmpty { d.genre = hit.genre }
        if d.language.isEmpty { d.language = hit.language }
        if d.coverURL == nil { d.coverURL = hit.coverURL } else if let c = hit.coverURL { d.moreCovers = [c] + d.moreCovers }
        d.source += " + TMDB"
        return d
    }

    // MARK: Scryfall (Magic: The Gathering; ohne Schlüssel)

    private struct ScryfallList: Decodable {
        struct Card: Decodable {
            struct Images: Decodable { let normal: String? }
            struct Face: Decodable { let image_uris: Images? }
            struct Prices: Decodable { let eur: String? }
            let name: String
            let set_name: String?
            let collector_number: String?
            let released_at: String?
            let type_line: String?
            let oracle_text: String?
            let lang: String?
            let image_uris: Images?
            let card_faces: [Face]?
            let prices: Prices?
        }
        let data: [Card]?
    }

    /// Sammlernummer ohne führende Nullen („025“ → „25“), für den Vergleich von Karten-Nummern.
    static func normNumber(_ s: String) -> String {
        var t = s.uppercased().filter { $0.isLetter || $0.isNumber }
        while t.count > 1, t.first == "0" { t.removeFirst() }
        return t
    }

    static func magicCards(_ raw: String, number: String? = nil, set: String? = nil) async -> [ItemDraft] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        func fetch(_ query: String) async -> ScryfallList? {
            guard let url = lookup.makeURL("https://api.scryfall.com/cards/search",
                                           ["q": query, "unique": "prints", "order": "released", "dir": "desc"]) else { return nil }
            return await get(url, headers: ["Accept": "application/json"])
        }
        // Mit erkannter Sammlernummer zuerst genau diese Ausgabe suchen, sonst alle Drucke des Namens.
        var list: ScryfallList?
        if let number, let n = Int(normNumber(number.split(separator: "/").first.map(String.init) ?? number)) {
            if let set, !set.isEmpty {
                list = await fetch("\(q) set:\(set) cn:\(n)")
                if (list?.data ?? []).isEmpty { list = nil }
            }
            if list == nil {
                list = await fetch("\(q) cn:\(n)")
                if (list?.data ?? []).isEmpty { list = nil }
            }
        }
        if list == nil { list = await fetch(q) }
        guard let r = list else { return [] }
        return (r.data ?? []).prefix(15).map { c in
            var d = ItemDraft(title: c.name, kind: .card)
            d.creator = [c.set_name, c.collector_number.map { "#\($0)" }].compactMap { $0 }.joined(separator: " ")
            d.publisher = "Magic: The Gathering"
            d.genre = c.type_line ?? ""
            d.year = c.released_at.flatMap { Int($0.prefix(4)) }
            d.summary = c.oracle_text ?? ""
            d.language = Languages.normalize(c.lang ?? "")
            d.coverURL = (c.image_uris?.normal ?? c.card_faces?.first?.image_uris?.normal).flatMap(URL.init(string:))
            d.source = "Scryfall"
            return d
        }
    }

    // MARK: Pokémon TCG (ohne Schlüssel, mit Mengenbegrenzung)

    private struct PokemonList: Decodable {
        struct Card: Decodable {
            struct SetInfo: Decodable { let name: String?; let releaseDate: String? }
            struct Images: Decodable { let large: String?; let small: String? }
            let name: String
            let number: String?
            let rarity: String?
            let supertype: String?
            let artist: String?
            let set: SetInfo?
            let images: Images?
        }
        let data: [Card]?
    }

    // TCGdex: kostenlos, ohne Schlüssel, zuverlässig und mit deutschen Kartennamen. Hauptquelle für Pokémon.
    private struct TCGdexBrief: Decodable { let id: String; let localId: String?; let name: String; let image: String? }
    private struct TCGdexCard: Decodable {
        struct SetInfo: Decodable { let name: String? }
        let name: String
        let localId: String?
        let image: String?
        let rarity: String?
        let category: String?
        let set: SetInfo?
    }

    private static func tcgdex(_ q: String, lang: String, number: String? = nil) async -> [ItemDraft] {
        guard let url = lookup.makeURL("https://api.tcgdex.net/v2/\(lang)/cards", ["name": q]),
              let list: [TCGdexBrief] = await get(url, timeout: 10), !list.isEmpty else { return [] }
        // Karten mit Bild zuerst; Einzelheiten (Set, Seltenheit) für die ersten Treffer nachladen.
        // Passt die erkannte Sammlernummer, steht die Karte zuerst (und fällt nicht aus den ersten 12 heraus).
        let wanted = number.map { normNumber($0.split(separator: "/").first.map(String.init) ?? $0) }
        // Genau dieser Name geht vor längeren („Milo“ vor „Milotic“).
        func exactFirst(_ l: [TCGdexBrief]) -> [TCGdexBrief] { l.filter { sameName($0.name, q) } + l.filter { !sameName($0.name, q) } }
        let matches = exactFirst(wanted.map { w in list.filter { $0.localId.map(normNumber) == w } } ?? [])
        let rest = exactFirst(list.filter { b in !matches.contains { $0.id == b.id } })
        let top = (matches + rest.filter { $0.image != nil } + rest.filter { $0.image == nil }).prefix(12)
        var details: [String: TCGdexCard] = [:]
        await withTaskGroup(of: (String, TCGdexCard?).self) { group in
            for b in top {
                group.addTask {
                    guard let u = URL(string: "https://api.tcgdex.net/v2/\(lang)/cards/\(b.id)") else { return (b.id, nil) }
                    let c: TCGdexCard? = await get(u, timeout: 10)
                    return (b.id, c)
                }
            }
            for await (id, c) in group { if let c { details[id] = c } }
        }
        return top.map { b in
            tcgdexDraft(name: b.name, localId: b.localId, image: b.image, details: details[b.id], lang: lang)
        }
    }

    private static func tcgdexDraft(name: String, localId: String?, image: String?, details c: TCGdexCard?, lang: String) -> ItemDraft {
        var d = ItemDraft(title: name, kind: .card)
        let number = (c?.localId ?? localId).map { "#\($0)" }
        d.creator = [c?.set?.name, number].compactMap { $0 }.joined(separator: " ")
        d.publisher = "Pokémon TCG"
        d.genre = [c?.category, c?.rarity].compactMap { $0 }.joined(separator: " · ")
        d.language = lang
        if let img = c?.image ?? image { d.coverURL = URL(string: img + "/high.png") }
        d.source = "TCGdex"
        return d
    }

    /// Nur Buchstaben und Ziffern, ohne Akzente und Großschreibung.
    private static func plain(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }
    private static func sameName(_ a: String, _ b: String) -> Bool { plain(a) == plain(b) }

    private struct TCGdexSet: Decodable {
        struct Count: Decodable { let official: Int? }
        let id: String
        let cardCount: Count?
    }
    private actor TCGdexSets {
        static let shared = TCGdexSets()
        private var sets: [TCGdexSet] = []
        func all() async -> [TCGdexSet] {
            if sets.isEmpty, let url = URL(string: "https://api.tcgdex.net/v2/en/sets") {
                let loaded: [TCGdexSet]? = await Catalogs.get(url, timeout: 10)
                sets = loaded ?? []
            }
            return sets
        }
    }

    /// Findet eine Pokémon-Karte über die aufgedruckte Nummer und den Umfang ihres Sets („006/015“).
    /// Zurück kommen nur Karten, deren Name auch im gelesenen Text steht.
    static func pokemonByNumber(_ fractions: [(number: String, total: String)], texts: [String]) async -> [ItemDraft] {
        let words = texts.map(plain)
        let german = texts.contains { $0.range(of: #"\bKP\b|Illustr|Schwäche|Rückzug|Unterstützer"#, options: .regularExpression) != nil }
        let english = texts.contains { $0.range(of: #"\bHP\b|weakness|retreat|your turn"#, options: [.regularExpression, .caseInsensitive]) != nil }
        let appGerman = Locale.current.language.languageCode?.identifier == "de"
        let main = (german || (appGerman && !english)) ? ["de", "en"] : ["en", "de"]
        for f in fractions.prefix(3) {
            guard let total = Int(f.total), let number = Int(f.number) else { continue }
            let sets = await TCGdexSets.shared.all().filter { $0.cardCount?.official == total }.prefix(8)
            guard !sets.isEmpty else { continue }
            for languages in [main, ["fr", "it", "es", "pt"]] {
                var found: [(set: Int, lang: Int, draft: ItemDraft)] = []
                await withTaskGroup(of: (Int, Int, ItemDraft)?.self) { group in
                    for (s, set) in sets.enumerated() {
                        for (l, lang) in languages.enumerated() {
                            group.addTask {
                                guard let u = URL(string: "https://api.tcgdex.net/v2/\(lang)/sets/\(set.id)/\(number)"),
                                      let c: TCGdexCard = await get(u, timeout: 10) else { return nil }
                                let name = plain(c.name)
                                guard name.count >= 3, words.contains(where: { $0.contains(name) }) else { return nil }
                                return (s, l, tcgdexDraft(name: c.name, localId: c.localId, image: nil, details: c, lang: lang))
                            }
                        }
                    }
                    for await hit in group { if let hit { found.append((hit.0, hit.1, hit.2)) } }
                }
                // Je Set nur die passendste Sprache.
                var seen = Set<Int>()
                let best = found.sorted { ($0.lang, $0.set) < ($1.lang, $1.set) }.filter { seen.insert($0.set).inserted }
                if !best.isEmpty { return best.map(\.draft) }
            }
        }
        return []
    }

    static func pokemonCards(_ raw: String, number: String? = nil) async -> [ItemDraft] {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        let lang = Locale.current.language.languageCode?.identifier == "de" ? "de" : "en"
        var hits = await tcgdex(term, lang: lang, number: number)
        // Kein Treffer mit genau diesem Namen: Vielleicht ist es eine englische Karte („Milo“ heißt auf Deutsch „Yarro“).
        if lang != "en", !hits.contains(where: { sameName($0.title, term) }) {
            let english = await tcgdex(term, lang: "en", number: number)
            if hits.isEmpty { hits = english } else { hits = english.filter { sameName($0.title, term) } + hits }
        }
        // Karten in anderen Sprachen (Französisch, Italienisch, Spanisch, Japanisch …) tragen dort ihren eigenen Namen.
        if hits.isEmpty {
            for other in ["fr", "it", "es", "pt", "ja", "ko", "zh-tw"] where other != lang {
                hits = await tcgdex(term, lang: other, number: number)
                if !hits.isEmpty { break }
            }
        }
        if !hits.isEmpty { return hits }
        return await pokemonTCGio(raw)
    }

    /// Ersatzquelle; der Dienst ist oft überlastet (502/503).
    private static func pokemonTCGio(_ raw: String) async -> [ItemDraft] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\"", with: "")
        guard !q.isEmpty,
              let url = lookup.makeURL("https://api.pokemontcg.io/v2/cards",
                                       ["q": "name:\"\(q)*\"", "pageSize": "15", "orderBy": "-set.releaseDate"]),
              let r: PokemonList = await get(url, timeout: 8) else { return [] }
        return (r.data ?? []).map { c in
            var d = ItemDraft(title: c.name, kind: .card)
            d.creator = [c.set?.name, c.number.map { "#\($0)" }].compactMap { $0 }.joined(separator: " ")
            d.publisher = "Pokémon TCG"
            d.genre = [c.supertype, c.rarity].compactMap { $0 }.joined(separator: " · ")
            d.year = c.set?.releaseDate.flatMap { Int($0.prefix(4)) }
            d.coverURL = (c.images?.large ?? c.images?.small).flatMap(URL.init(string:))
            d.source = "Pokémon TCG"
            return d
        }
    }

    // MARK: Rebrickable (LEGO-Sets; kostenloser Schlüssel)

    private struct RebrickableList: Decodable {
        struct SetInfo: Decodable {
            let set_num: String
            let name: String
            let year: Int?
            let num_parts: Int?
            let set_img_url: String?
        }
        let results: [SetInfo]?
    }

    /// LEGO-Sets per Name oder Setnummer (z. B. „75192“).
    static func legoSets(_ raw: String) async -> [ItemDraft] {
        guard let key = Keychain.get("rebrickableKey"), !key.isEmpty else { return [] }
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty,
              let url = lookup.makeURL("https://rebrickable.com/api/v3/lego/sets/", ["search": q, "page_size": "15"]),
              let r: RebrickableList = await get(url, headers: ["Authorization": "key \(key)", "Accept": "application/json"]) else { return [] }
        return (r.results ?? []).map { s in
            var d = ItemDraft(title: s.name, kind: .lego)
            d.creator = String(localized: "Set \(s.set_num)")
            d.publisher = "LEGO"
            d.year = s.year
            if let n = s.num_parts { d.summary = String(localized: "\(n) Teile") }
            d.coverURL = s.set_img_url.flatMap(URL.init(string:))
            d.source = "Rebrickable"
            return d
        }
    }

    // MARK: Comic Vine (Hefte; kostenloser Schlüssel, nur nicht-kommerzielle Nutzung)

    private struct ComicVineList: Decodable {
        struct Issue: Decodable {
            struct Volume: Decodable { let name: String? }
            struct Image: Decodable { let original_url: String?; let medium_url: String? }
            let name: String?
            let issue_number: String?
            let cover_date: String?
            let deck: String?
            let volume: Volume?
            let image: Image?
        }
        let results: [Issue]?
    }

    static func comics(_ raw: String) async -> [ItemDraft] {
        guard let key = Keychain.get("comicVineKey"), !key.isEmpty else { return [] }
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty,
              let url = lookup.makeURL("https://comicvine.gamespot.com/api/search/",
                                       ["api_key": key, "format": "json", "resources": "issue", "query": q, "limit": "15",
                                        "field_list": "name,issue_number,cover_date,deck,volume,image"]),
              let r: ComicVineList = await lookup.fetch(url) else { return [] }
        return (r.results ?? []).compactMap { i in
            guard let series = i.volume?.name ?? i.name else { return nil }
            var title = series
            if let n = i.issue_number, !n.isEmpty { title += " #\(n)" }
            if let n = i.name, !n.isEmpty, n != series { title += " – \(n)" }
            var d = ItemDraft(title: title, kind: .comic)
            d.year = i.cover_date.flatMap { Int($0.prefix(4)) }
            d.summary = i.deck ?? ""
            d.coverURL = (i.image?.original_url ?? i.image?.medium_url).flatMap(URL.init(string:))
            d.source = "Comic Vine"
            return d
        }
    }
}
