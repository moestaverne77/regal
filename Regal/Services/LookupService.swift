#if canImport(AppKit)
import AppKit
#endif
import Foundation

struct ItemDraft: Identifiable, Hashable {
    let id = UUID()
    var title: String
    var kind: MediaKind
    var creator = ""
    var genre = ""
    var publisher = ""
    var language = ""
    var year: Int?
    var pageCount: Int?
    var summary = ""
    var barcode = ""
    var coverURL: URL?
    var moreCovers: [URL] = []
    var discogsID: Int?
    var source = ""
}

/// Anbieter, gegen die der Bestand abgeglichen werden kann.
enum CatalogProvider: String, CaseIterable, Identifiable {
    case automatic, dnb, googleBooks, openLibrary, discogs, musicBrainz, upcItemDB
    var id: String { rawValue }

    var name: String {
        switch self {
        case .automatic: String(localized: "Automatisch (alle Quellen)")
        case .dnb: "Deutsche Nationalbibliothek"
        case .googleBooks: "Google Books"
        case .openLibrary: "Open Library"
        case .discogs: "Discogs"
        case .musicBrainz: "MusicBrainz"
        case .upcItemDB: "UPCitemdb"
        }
    }
    var note: String {
        switch self {
        case .automatic: String(localized: "Fragt die Quellen nacheinander ab")
        case .dnb: String(localized: "Bücher: Verlag, Jahr, Seiten")
        case .googleBooks: String(localized: "Bücher")
        case .openLibrary: String(localized: "Bücher")
        case .discogs: String(localized: "LPs und CDs")
        case .musicBrainz: String(localized: "LPs und CDs")
        case .upcItemDB: String(localized: "Filme, Spiele, Sonstiges")
        }
    }
    /// Für diese Typen liefert der Anbieter etwas.
    var kinds: Set<MediaKind> {
        switch self {
        case .automatic: Set(MediaKind.allCases)
        case .dnb, .googleBooks, .openLibrary: [.book]
        case .discogs, .musicBrainz: [.lp, .cd]
        case .upcItemDB: [.dvd, .bluray, .game, .other, .cd, .lp]
        }
    }
}

/// Sucht Artikel per ISBN/EAN oder Titel in offenen bzw. frei zugänglichen Katalogen.
/// Amazon wird bewusst nicht gescrapt (Nutzungsbedingungen, instabil, keine freie API).
struct LookupService {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "Regal/1.0 (private collection app for macOS)"]
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    // MARK: Einstieg

    func search(_ raw: String, kind: MediaKind?, cardNumber: String? = nil, cardSet: String? = nil) async -> [ItemDraft] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let code = q.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
        let looksLikeCode = [8, 10, 12, 13].contains(code.count)
            && code.dropLast().allSatisfy(\.isNumber) && (code.last?.isNumber == true || code.last == "X")

        var found: [ItemDraft] = []
        if looksLikeCode {
            let isBook = code.count == 10 || code.hasPrefix("978") || code.hasPrefix("979")
            if isBook, kind == nil || kind == .book || kind == .comic {
                found = await googleBooks("isbn:\(code)")
                if found.isEmpty { found = await openLibrary(isbn: code) }
                // Deutsche Nationalbibliothek: Fallback, und Ergänzung fehlender Angaben (Verlag, Jahr, Seiten, Autor).
                let dnb = await DNBCatalog.draft(code: code)
                if found.isEmpty, let dnb { found = [dnb] }
                else if let dnb, found[0].publisher.isEmpty || found[0].year == nil || found[0].pageCount == nil || found[0].creator.isEmpty {
                    if found[0].publisher.isEmpty { found[0].publisher = dnb.publisher }
                    if found[0].year == nil { found[0].year = dnb.year }
                    if found[0].pageCount == nil { found[0].pageCount = dnb.pageCount }
                    if found[0].creator.isEmpty { found[0].creator = dnb.creator }
                }
                if let dnb, found[0].language.isEmpty { found[0].language = dnb.language }
            }
            if found.isEmpty, kind == nil || kind == .cd || kind == .lp {
                async let d = discogs(["barcode": code])
                async let m = musicBrainz("barcode:\(code)")
                found = Self.merged(await d, await m)
            }
            if found.isEmpty { found = await upcItemDB(lookup: code) }
            // Filme: Regie, Jahr, Inhalt und Poster aus TMDB ergänzen (falls ein Schlüssel hinterlegt ist).
            if let first = found.first, first.kind == .dvd || first.kind == .bluray { found[0] = await Catalogs.enrichFilm(first) }
            for i in found.indices where found[i].barcode.isEmpty { found[i].barcode = code }
        } else {
            async let books: [ItemDraft] = (kind == nil || kind == .book || kind == .comic) ? googleBooks("intitle:\(q)") : []
            async let tmdbFilms: [ItemDraft] = (kind == nil || kind == .dvd || kind == .bluray) ? Catalogs.tmdb(q, kind: kind) : []
            async let magic: [ItemDraft] = (kind == nil || kind == .card) ? Catalogs.magicCards(q, number: cardNumber, set: cardSet) : []
            async let pokemon: [ItemDraft] = (kind == nil || kind == .card) ? Catalogs.pokemonCards(q, number: cardNumber) : []
            // Lorcana nur bei gewähltem Typ „Sammelkarte“: dafür wird einmal die Kartendatenbank geladen.
            async let lorcana: [ItemDraft] = kind == .card ? Lorcana.shared.search(q) : []
            async let yugioh: [ItemDraft] = kind == .card ? CardGames.yugiohByName(q) : []
            async let onePiece: [ItemDraft] = kind == .card ? CardGames.onePieceByName(q) : []
            async let riftbound: [ItemDraft] = kind == .card ? CardGames.riftboundByName(q) : []
            async let coded: [ItemDraft] = kind == .card ? CardGames.identify([q]) : []
            async let lego: [ItemDraft] = (kind == nil || kind == .lego) ? Catalogs.legoSets(q) : []
            async let comics: [ItemDraft] = (kind == nil || kind == .comic) ? Catalogs.comics(q) : []
            async let music: [ItemDraft] = (kind == nil || kind == .cd || kind == .lp) ? musicSearch(q, kind: kind) : []
            async let films: [ItemDraft] = (kind == nil || [.dvd, .bluray, .game, .boardgame, .other].contains(kind!)) ? upcItemDB(search: q) : []
            async let igdb: [ItemDraft] = (kind == nil || kind == .game || kind == .other) ? WebCovers.igdbGames(q) : []
            async let rawg: [ItemDraft] = (kind == nil || kind == .game || kind == .other) ? WebCovers.rawgGames(q) : []
            async let bgg: [ItemDraft] = (kind == nil || kind == .boardgame || kind == .other) ? BoardGameGeek.search(q) : []
            let boardGames = await bgg
            var games = await igdb
            // RAWG ergänzt nur, was IGDB nicht kennt (gleicher Titel und Jahr = gleiches Spiel).
            let known = Set(games.map { "\($0.title.lowercased())|\($0.year ?? 0)" })
            games += await rawg.filter { !known.contains("\($0.title.lowercased())|\($0.year ?? 0)") }
            // Bei gewähltem Typ „Spiel“ stehen die Spiele-Treffer vorn.
            let filmList = (await tmdbFilms) + (await films)
            if kind == .card {
                // Eine eingegebene Kartenkennung (z. B. „OP01-001“) steht vorn.
                found = (await coded) + (await magic) + (await pokemon) + (await lorcana)
                found += (await yugioh) + (await onePiece) + (await riftbound)
            } else if kind == .lego {
                found = await lego
            } else if kind == .comic {
                found = (await comics) + (await books)
            } else if kind == .boardgame {
                found = boardGames + filmList
            } else if kind == .game {
                found = games + filmList
            } else {
                let bookList = await books, musicList = await music
                // Ohne gewählten Typ kommen Karten, LEGO und Comics nur mit wenigen Treffern dazu.
                let extra = Array((await magic).prefix(3)) + Array((await pokemon).prefix(3)) + Array((await lego).prefix(3)) + Array((await comics).prefix(3))
                found = bookList + musicList + filmList + games + boardGames + extra
            }
        }
        if let kind, kind != .book {
            // LP/CD sind bei MusicBrainz nicht immer sauber getrennt – der Nutzer-Filter gewinnt.
            found = found.map { var d = $0; if d.kind != .book || kind == .comic { d.kind = kind }; return d }
        }
        return found
    }

    /// Datensatz zu einer Nummer bei genau einem Anbieter (für den Bestandsabgleich).
    func draft(code: String, kind: MediaKind, provider: CatalogProvider) async -> ItemDraft? {
        switch provider {
        case .automatic: return await search(code, kind: kind).first
        case .dnb: return await DNBCatalog.draft(code: code)
        case .googleBooks: return await googleBooks("isbn:\(code)").first
        case .openLibrary: return await openLibrary(isbn: code).first
        case .discogs: return await discogs(["barcode": code]).first
        case .musicBrainz: return await musicBrainz("barcode:\(code)").first
        case .upcItemDB: return await upcItemDB(lookup: code).first
        }
    }

    // Für Empfehlungen
    func booksBy(author: String) async -> [ItemDraft] { await googleBooks("inauthor:\"\(author)\"") }
    func booksIn(subject: String) async -> [ItemDraft] { await googleBooks("subject:\"\(subject)\"") }
    func releasesBy(artist: String) async -> [ItemDraft] { await musicBrainz("artist:\"\(artist)\"") }

    func coverData(from url: URL) async -> Data? {
        var secure = url
        if url.scheme == "http", var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.scheme = "https"; secure = c.url ?? url
        }
        var request = URLRequest(url: secure)
        if let host = url.host, host.hasSuffix("discogs.com"), let token = Keychain.get("discogsToken"), !token.isEmpty {
            request.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = try? await Self.session.data(for: request),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              ImageTools.pixelSize(data) != nil else { return nil }
        return CoverImage.optimized(data)
    }

    // MARK: Google Books

    private struct GBResponse: Decodable { let items: [GBVolume]? }
    private struct GBVolume: Decodable { let volumeInfo: GBInfo }
    private struct GBInfo: Decodable {
        let title: String?; let subtitle: String?; let authors: [String]?
        let publisher: String?; let publishedDate: String?; let description: String?
        let pageCount: Int?; let categories: [String]?; let imageLinks: GBImages?
        let industryIdentifiers: [GBId]?; let language: String?
    }
    private struct GBImages: Decodable { let thumbnail: String?; let smallThumbnail: String? }
    private struct GBId: Decodable { let type: String; let identifier: String }

    private func googleBooks(_ q: String) async -> [ItemDraft] {
        guard let url = makeURL("https://www.googleapis.com/books/v1/volumes",
                                ["q": q, "maxResults": "10", "printType": "books"]),
              let res: GBResponse = await fetch(url) else { return [] }
        return (res.items ?? []).compactMap { v in
            let i = v.volumeInfo
            guard let title = i.title else { return nil }
            var d = ItemDraft(title: [title, i.subtitle].compactMap { $0 }.joined(separator: " – "), kind: .book)
            d.creator = (i.authors ?? []).joined(separator: ", ")
            d.publisher = i.publisher ?? ""
            d.language = Languages.normalize(i.language ?? "")
            d.year = i.publishedDate.flatMap { Int($0.prefix(4)) }
            d.summary = i.description ?? ""
            d.pageCount = i.pageCount
            d.genre = i.categories?.first ?? ""
            d.barcode = i.industryIdentifiers?.first { $0.type == "ISBN_13" }?.identifier ?? ""
            if let s = i.imageLinks?.thumbnail ?? i.imageLinks?.smallThumbnail {
                d.coverURL = URL(string: s.replacingOccurrences(of: "http://", with: "https://")
                    .replacingOccurrences(of: "&edge=curl", with: "")
                    .replacingOccurrences(of: "zoom=1", with: "zoom=2"))
            }
            d.source = "Google Books"
            return d
        }
    }

    // MARK: Open Library (Fallback für ISBN)

    private struct OLBook: Decodable {
        struct Named: Decodable { let name: String }
        struct Cover: Decodable { let large: String?; let medium: String? }
        let title: String?; let authors: [Named]?; let publishers: [Named]?
        let publish_date: String?; let number_of_pages: Int?
        let subjects: [Named]?; let cover: Cover?
        struct Lang: Decodable { let key: String }
        let languages: [Lang]?
    }

    private func openLibrary(isbn: String) async -> [ItemDraft] {
        guard let url = makeURL("https://openlibrary.org/api/books",
                                ["bibkeys": "ISBN:\(isbn)", "format": "json", "jscmd": "data"]),
              let res: [String: OLBook] = await fetch(url),
              let b = res.values.first, let title = b.title else { return [] }
        var d = ItemDraft(title: title, kind: .book)
        d.creator = (b.authors ?? []).map(\.name).joined(separator: ", ")
        d.publisher = b.publishers?.first?.name ?? ""
        d.language = Languages.normalize(b.languages?.first?.key.split(separator: "/").last.map(String.init) ?? "")
        d.year = b.publish_date.flatMap { s in s.split(separator: " ").compactMap { Int($0) }.first(where: { $0 > 1400 }) }
        d.pageCount = b.number_of_pages
        d.genre = b.subjects?.first?.name ?? ""
        d.coverURL = (b.cover?.large ?? b.cover?.medium).flatMap(URL.init(string:))
        d.barcode = isbn
        d.source = "Open Library"
        return [d]
    }

    // MARK: Discogs (CD / LP) – braucht persönlichen Zugriffstoken

    private struct DiscogsResponse: Decodable { let results: [DiscogsResult]? }
    private struct DiscogsResult: Decodable {
        let id: Int
        let title: String
        let year: String?
        let thumb: String?
        let cover_image: String?
        let genre: [String]?
        let style: [String]?
        let label: [String]?
        let format: [String]?
        let barcode: [String]?
    }

    private func musicSearch(_ q: String, kind: MediaKind?) async -> [ItemDraft] {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        // ASIN (Amazon-Nummer, z. B. B000002UB2): MusicBrainz speichert sie bei vielen Veröffentlichungen.
        if Self.looksLikeASIN(t) {
            let r = await musicBrainz("asin:\(t.uppercased())")
            if !r.isEmpty { return r }
        }
        // Immer beide fragen: Bei manchen Platten (etwa aus der DDR) hat nur einer von beiden den richtigen Eintrag.
        async let d = discogs(["q": t, "format": kind == .lp ? "Vinyl" : (kind == .cd ? "CD" : "")])
        async let m = musicBrainz(Self.luceneEscape(t))
        // Katalognummer (z. B. „8 55 348“ bei Amiga/DDR): beide Verzeichnisse auch gezielt danach fragen.
        let byNumber = Self.looksLikeCatalogNumber(t) ? await musicByCatalog(t) : []
        var found = Self.merged(byNumber, Self.merged(await d, await m))
        if found.isEmpty { found = await musicBrainzSplit(t) }
        return found
    }

    /// Treffer beider Verzeichnisse abwechselnd zusammenführen (damit keines das andere verdrängt), doppelte nur einmal.
    static func merged(_ a: [ItemDraft], _ b: [ItemDraft]) -> [ItemDraft] {
        var out: [ItemDraft] = [], seen = Set<String>()
        for i in 0..<max(a.count, b.count) {
            for d in [i < a.count ? a[i] : nil, i < b.count ? b[i] : nil].compactMap({ $0 }) {
                let key = "\(HitFinder.normalize(d.title))|\(HitFinder.normalize(d.creator))|\(d.year ?? 0)"
                if seen.insert(key).inserted { out.append(d) }
            }
        }
        return out
    }

    /// Katalognummer eines Labels, z. B. „8 55 348“, „6.25070 BL“ oder „ST-11593“.
    func musicByCatalog(_ catno: String) async -> [ItemDraft] {
        async let d = discogs(["catno": catno])
        async let m = musicBrainz("catno:\"\(Self.luceneEscape(catno))\"")
        return Self.merged(await m, await d)
    }

    /// Album mit genau diesem Namen – bei Discogs und zusätzlich immer bei MusicBrainz (dort sind auch DDR-Platten gut erfasst).
    func musicByTitle(_ title: String) async -> [ItemDraft] {
        async let d = discogs(["release_title": title])
        async let m = musicBrainz("release:\"\(Self.luceneEscape(title))\"")
        return Self.merged(Array(await d.prefix(6)), await m)
    }

    /// Titel von der Rückseite: Discogs sucht nach Titeln in der Titelliste, MusicBrainz nach Aufnahmen.
    func musicByTracks(_ tracks: [String], artist: String?) async -> [ItemDraft] {
        let t = Array(tracks.prefix(3))
        guard !t.isEmpty else { return [] }
        var found: [ItemDraft] = []
        for title in t.prefix(2) {
            found += await discogs(["track": title, "artist": artist ?? ""])
        }
        if found.isEmpty, t.count >= 2 {
            let artistPart = (artist?.isEmpty == false) ? " AND artist:(\(Self.luceneEscape(artist!)))" : ""
            found = await musicBrainz("recording:\"\(Self.luceneEscape(t[0]))\" AND recording:\"\(Self.luceneEscape(t[1]))\"\(artistPart)")
        }
        var seen = Set<Int>()
        return found.filter { d in d.discogsID.map { seen.insert($0).inserted } ?? true }
    }

    static func looksLikeASIN(_ s: String) -> Bool {
        s.count == 10 && s.uppercased().hasPrefix("B0") && s.allSatisfy { $0.isLetter || $0.isNumber } && !s.allSatisfy(\.isNumber)
    }

    static func looksLikeCatalogNumber(_ s: String) -> Bool {
        guard s.count >= 4, s.count <= 24, s.filter(\.isNumber).count >= 3 else { return false }
        return s.range(of: #"^[A-Za-z0-9]{1,6}[\s.\-/][A-Za-z0-9\s.\-/]{2,}$"#, options: .regularExpression) != nil
            || s.range(of: #"^[A-Za-z]{1,4}\d{3,}$"#, options: .regularExpression) != nil
    }

    /// Sonderzeichen der Lucene-Suche von MusicBrainz entschärfen.
    static func luceneEscape(_ s: String) -> String {
        var out = ""
        for ch in s {
            if "+-&|!(){}[]^\"~*?:\\/".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    /// „Künstler Titel“ ohne Trennzeichen: ein paar Aufteilungen nacheinander versuchen.
    private func musicBrainzSplit(_ q: String) async -> [ItemDraft] {
        let words = q.split(separator: " ").map(String.init)
        guard words.count >= 2 else { return [] }
        var cuts = [1, 2, words.count - 1, words.count - 2].filter { $0 >= 1 && $0 < words.count }
        var seen = Set<Int>(); cuts = cuts.filter { seen.insert($0).inserted }
        for cut in cuts.prefix(3) {
            let artist = Self.luceneEscape(words[..<cut].joined(separator: " "))
            let title = Self.luceneEscape(words[cut...].joined(separator: " "))
            let r = await musicBrainz("artist:(\(artist)) AND release:(\(title))")
            if !r.isEmpty { return r }
        }
        return []
    }

    private func discogs(_ params: [String: String]) async -> [ItemDraft] {
        guard let token = Keychain.get("discogsToken"), !token.isEmpty else { return [] }
        var query = params.filter { !$0.value.isEmpty }
        query["type"] = "release"
        query["per_page"] = "12"
        guard let url = makeURL("https://api.discogs.com/database/search", query) else { return [] }
        var req = URLRequest(url: url)
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await Self.session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let res = try? JSONDecoder().decode(DiscogsResponse.self, from: data) else { return [] }
        return (res.results ?? []).map { r in
            // Discogs liefert "Interpret - Titel"
            let parts = r.title.components(separatedBy: " - ")
            let formats = (r.format ?? []).joined(separator: " ").lowercased()
            var d = ItemDraft(title: parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : r.title,
                              kind: (formats.contains("vinyl") || formats.contains("lp")) ? .lp : .cd)
            d.creator = parts.count > 1 ? parts[0] : ""
            d.publisher = r.label?.first ?? ""
            d.year = r.year.flatMap(Int.init)
            d.genre = (r.genre?.first ?? "") + ((r.style?.first).map { " / \($0)" } ?? "")
            d.barcode = r.barcode?.first(where: { $0.allSatisfy(\.isNumber) }) ?? params["barcode"] ?? ""
            d.coverURL = (r.cover_image ?? r.thumb).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            d.discogsID = r.id
            d.source = "Discogs"
            return d
        }
    }

    // MARK: MusicBrainz + Cover Art Archive (CD / LP)

    private struct MBResponse: Decodable { let releases: [MBRelease]? }
    private struct MBRelease: Decodable {
        struct Credit: Decodable { let name: String? }
        struct LabelInfo: Decodable { struct Label: Decodable { let name: String? }; let label: Label? }
        struct Media: Decodable { let format: String? }
        struct Tag: Decodable { let name: String }
        let id: String; let title: String; let date: String?; let barcode: String?
        let credits: [Credit]?; let labelInfo: [LabelInfo]?; let media: [Media]?; let tags: [Tag]?
        enum CodingKeys: String, CodingKey {
            case id, title, date, barcode, media, tags
            case credits = "artist-credit", labelInfo = "label-info"
        }
    }

    private func musicBrainz(_ q: String) async -> [ItemDraft] {
        guard let url = makeURL("https://musicbrainz.org/ws/2/release/",
                                ["query": q, "fmt": "json", "limit": "10"]) else { return [] }
        // MusicBrainz erlaubt eine Anfrage pro Sekunde; bei „busy“ einmal wiederholen.
        await MusicBrainzGate.shared.wait()
        var response: MBResponse? = await fetch(url)
        if response == nil {
            try? await Task.sleep(for: .seconds(1.5))
            await MusicBrainzGate.shared.wait()
            response = await fetch(url)
        }
        guard let res = response else { return [] }
        return (res.releases ?? []).map { r in
            let format = r.media?.first?.format?.lowercased() ?? ""
            var d = ItemDraft(title: r.title, kind: (format.contains("vinyl") || format.contains("12")) ? .lp : .cd)
            d.creator = (r.credits ?? []).compactMap(\.name).joined(separator: ", ")
            d.publisher = r.labelInfo?.first?.label?.name ?? ""
            d.year = r.date.flatMap { Int($0.prefix(4)) }
            d.genre = r.tags?.first?.name.capitalized ?? ""
            d.barcode = r.barcode ?? ""
            d.coverURL = URL(string: "https://coverartarchive.org/release/\(r.id)/front-500")
            d.source = "MusicBrainz"
            return d
        }
    }

    // MARK: UPCitemdb (DVD, Blu-ray, Sonstiges – kostenlose Testschnittstelle, begrenzt)

    private struct UPCResponse: Decodable { let items: [UPCItem]? }
    private struct UPCItem: Decodable {
        let title: String?; let brand: String?; let category: String?
        let description: String?; let images: [String]?; let ean: String?
    }

    private func upcItemDB(lookup code: String) async -> [ItemDraft] {
        guard let url = makeURL("https://api.upcitemdb.com/prod/trial/lookup", ["upc": code]),
              let res: UPCResponse = await fetch(url) else { return [] }
        return (res.items ?? []).compactMap(upcDraft)
    }

    private func upcItemDB(search q: String) async -> [ItemDraft] {
        guard let url = makeURL("https://api.upcitemdb.com/prod/trial/search", ["s": q, "type": "product"]),
              let res: UPCResponse = await fetch(url) else { return [] }
        return (res.items ?? []).prefix(10).compactMap(upcDraft)
    }

    private func upcDraft(_ i: UPCItem) -> ItemDraft? {
        guard let title = i.title else { return nil }
        let t = title.lowercased()
        let platforms = ["ps2", "ps3", "ps4", "ps5", "playstation", "xbox", "nintendo", "wii", "(pc)", "pc-spiel", "pc game"]
        let boardTerms = ["brettspiel", "gesellschaftsspiel", "board game", "kartenspiel", "card game", "familienspiel"]
        let kind: MediaKind =
            boardTerms.contains(where: { t.contains($0) }) ? .boardgame :
            platforms.contains(where: { t.contains($0) }) ? .game :
            t.contains("blu-ray") || t.contains("bluray") || t.contains("blu ray") ? .bluray :
            t.contains("dvd") ? .dvd :
            t.contains("vinyl") || t.contains(" lp") ? .lp :
            t.contains(" cd") ? .cd : .other
        var d = ItemDraft(title: title, kind: kind)
        d.creator = i.brand ?? ""
        d.genre = i.category?.components(separatedBy: ">").last?.trimmingCharacters(in: .whitespaces) ?? ""
        d.summary = i.description ?? ""
        d.barcode = i.ean ?? ""
        let imgs = (i.images ?? []).map { $0.replacingOccurrences(of: "http://", with: "https://") }.compactMap(URL.init(string:))
        d.coverURL = imgs.first
        d.moreCovers = Array(imgs.dropFirst().prefix(3))
        d.source = "UPCitemdb"
        return d
    }

    // MARK: Helfer

    func makeURL(_ base: String, _ query: [String: String]) -> URL? {
        var c = URLComponents(string: base)
        c?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        // „+“ bleibt von URLComponents unkodiert und würde als Leerzeichen gelesen (z. B. „C++“).
        if let encoded = c?.percentEncodedQuery {
            c?.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        return c?.url
    }

    func fetch<T: Decodable>(_ url: URL) async -> T? {
        guard let (data, resp) = try? await Self.session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

/// Hält die Abstände zwischen Anfragen an MusicBrainz ein (höchstens eine pro Sekunde).
actor MusicBrainzGate {
    static let shared = MusicBrainzGate()
    private var next = Date.distantPast
    func wait() async {
        let slot = max(Date(), next)
        next = slot.addingTimeInterval(1.1)
        let delay = slot.timeIntervalSinceNow
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
    }
}
