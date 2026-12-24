import Foundation

/// Disney Lorcana. Quelle ist LorcanaJSON (lorcanajson.org, Nutzung unter Ravensburgers Community Code Policy):
/// eine Datei je Sprache mit allen Karten. Sie wird beim ersten Gebrauch geladen, auf dem Gerät durchsucht und
/// nach einer Woche erneuert. Gesucht wird also lokal, es gehen keine Suchbegriffe hinaus.
actor Lorcana {
    static let shared = Lorcana()

    private struct Card: Decodable {
        struct Images: Decodable { let full: String?; let thumbnail: String? }
        let fullName: String
        let name: String
        let version: String?
        let fullIdentifier: String      // „235/204 • DE • 9“
        let number: Int?
        let setCode: String
        let type: String?
        let rarity: String?
        let fullText: String?
        let images: Images?
    }
    private struct Database: Decodable {
        struct CardSet: Decodable { let name: String?; let releaseDate: String? }
        let sets: [String: CardSet]
        let cards: [Card]
    }

    private static let languages = ["de", "en", "fr", "it"]
    private var loaded: [String: Database] = [:]

    private static var appLanguage: String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return languages.contains(code) ? code : "en"
    }

    private func database(_ language: String) async -> Database? {
        if let db = loaded[language] { return db }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let file = folder.appendingPathComponent("lorcana-\(language).json")
        let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        let cached = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Database.self, from: $0) }
        if let cached, let changed, changed > Date.now.addingTimeInterval(-7 * 86_400) {
            loaded[language] = cached
            return cached
        }
        if let url = URL(string: "https://lorcanajson.org/files/current/\(language)/allCards.json"),
           let (data, response) = try? await LookupService.session.data(from: url),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let fresh = try? JSONDecoder().decode(Database.self, from: data) {
            try? data.write(to: file, options: .atomic)
            loaded[language] = fresh
            return fresh
        }
        loaded[language] = cached      // ohne Netz lieber der alte Stand
        return cached
    }

    /// Kleinschreibung ohne Akzente und Satzzeichen, damit „Fröhlich wie der Morgen“ auch bei Lesefehlern passt.
    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// Die Fußzeile einer Karte, z. B. „235/204 • DE • 9“.
    private struct Footer {
        var number: Int
        var total: String
        var language: String
        var set: String
    }

    private static func footer(in text: String) -> Footer? {
        let pattern = #"(\d{1,3})\s*/\s*([A-Z]?\d{1,3})[^A-Z0-9]{0,6}(DE|EN|FR|IT)[^A-Z0-9]{0,6}(Q?\d{1,2})\b"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        let part = { (i: Int) in Range(m.range(at: i), in: text).map { String(text[$0]).uppercased() } ?? "" }
        guard let number = Int(part(1)) else { return nil }
        return Footer(number: number, total: part(2), language: part(3).lowercased(), set: part(4))
    }

    private func draft(_ card: Card, in db: Database, language: String) -> ItemDraft {
        let set = db.sets[card.setCode]
        var d = ItemDraft(title: card.fullName, kind: .card)
        d.creator = [set?.name, card.number.map { "#\($0)" }].compactMap { $0 }.joined(separator: " ")
        d.publisher = "Disney Lorcana"
        d.genre = [card.type, card.rarity].compactMap { $0 }.joined(separator: " · ")
        d.year = set?.releaseDate.flatMap { Int($0.prefix(4)) }
        d.summary = card.fullText ?? ""
        d.language = language
        d.coverURL = (card.images?.full ?? card.images?.thumbnail).flatMap(URL.init(string:))
        d.source = "LorcanaJSON"
        return d
    }

    /// Suche nach Name (und Untertitel) oder nach der Fußzeile der Karte; neueste Sets zuerst.
    func search(_ raw: String) async -> [ItemDraft] {
        if Self.footer(in: raw) != nil { return await identify([raw]) }
        let words = Self.folded(raw).split(separator: " ")
        guard words.joined().count >= 3 else { return [] }
        var languages = [Self.appLanguage]
        if languages[0] != "en" { languages.append("en") }
        for language in languages {
            guard let db = await database(language) else { continue }
            let hits = db.cards.filter { card in
                let name = Self.folded(card.fullName)
                return words.allSatisfy { name.contains($0) }
            }
            if !hits.isEmpty {
                return hits.reversed().prefix(20).map { draft($0, in: db, language: language) }
            }
        }
        return []
    }

    /// Erkennt die Karte aus dem gelesenen Text eines Fotos: am sichersten über die Fußzeile (Nummer, Sprache, Set),
    /// sonst über Name **und** Untertitel.
    func identify(_ lines: [String]) async -> [ItemDraft] {
        let footer = Self.footer(in: lines.joined(separator: " "))
        let language = footer?.language ?? Self.appLanguage
        guard let db = await database(language) else { return [] }
        if let footer {
            let start = "\(footer.number)/\(footer.total) "
            let exact = db.cards.filter { $0.setCode.uppercased() == footer.set && $0.fullIdentifier.uppercased().hasPrefix(start) }
            if !exact.isEmpty { return exact.map { draft($0, in: db, language: language) } }
        }
        let text = " " + Self.folded(lines.joined(separator: " ")) + " "
        let hits = db.cards.filter { card in
            guard let version = card.version else { return false }
            return text.contains(" \(Self.folded(card.name)) ") && text.contains(" \(Self.folded(version)) ")
        }
        return hits.reversed().prefix(12).map { draft($0, in: db, language: language) }
    }

    /// Ob der Text nach einer Lorcana-Karte aussieht. Nur dann lohnt es, die Datenbank zu laden.
    static func looksLikeLorcana(_ lines: [String]) -> Bool {
        let text = lines.joined(separator: " ")
        return footer(in: text) != nil || text.localizedCaseInsensitiveContains("lorcana")
            || text.range(of: #"\d\s*/\s*204\b"#, options: .regularExpression) != nil
    }
}
