import Foundation

/// Brettspiele per Titel über BoardGameGeek. BGG verlangt seit 2025 einen kostenlosen Zugriffstoken
/// (boardgamegeek.com/applications) und eine Quellenangabe; BGG prüft jeden Antrag (Spenden gelten dort als kommerziell).
enum BoardGameGeek {
    private struct Thing {
        var id = ""
        var name = ""
        var year: Int?
        var image = ""
        var description = ""
        var designers: [String] = []
        var publishers: [String] = []
        var minPlayers: Int?
        var maxPlayers: Int?
        var playingTime: Int?
    }

    private final class Parser: NSObject, XMLParserDelegate {
        var things: [Thing] = []
        private var current: Thing?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement el: String, namespaceURI: String?, qualifiedName: String?,
                    attributes a: [String: String] = [:]) {
            text = ""
            switch el {
            case "item": current = Thing(id: a["id"] ?? "")
            case "name": if a["type"] == "primary" { current?.name = a["value"] ?? "" }
            case "yearpublished": current?.year = Int(a["value"] ?? "")
            case "minplayers": current?.minPlayers = Int(a["value"] ?? "")
            case "maxplayers": current?.maxPlayers = Int(a["value"] ?? "")
            case "playingtime": current?.playingTime = Int(a["value"] ?? "")
            case "link":
                if a["type"] == "boardgamedesigner", let v = a["value"] { current?.designers.append(v) }
                if a["type"] == "boardgamepublisher", let v = a["value"] { current?.publishers.append(v) }
            default: break
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, didEndElement el: String, namespaceURI: String?, qualifiedName: String?) {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch el {
            case "image": current?.image = t
            case "description": current?.description = t
            case "item": if let c = current { things.append(c); current = nil }
            default: break
            }
        }
    }

    private static var token: String? {
        let t = Keychain.get("bggToken") ?? ""
        return t.isEmpty ? nil : t
    }

    private static func fetchXML(_ path: String, _ query: [String: String]) async -> [Thing] {
        guard let token else { return [] }
        var c = URLComponents(string: "https://boardgamegeek.com/xmlapi2/\(path)")!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("Regal/1.0 (private collection app for macOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        let parser = Parser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.things
    }

    static func search(_ q: String) async -> [ItemDraft] {
        guard token != nil else { return [] }
        let hits = await fetchXML("search", ["query": q, "type": "boardgame"]).prefix(8)
        guard !hits.isEmpty else { return [] }
        let details = await fetchXML("thing", ["id": hits.map(\.id).joined(separator: ",")])
        let byID = Dictionary(details.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return hits.map { hit in
            let t = byID[hit.id] ?? hit
            var d = ItemDraft(title: t.name, kind: .boardgame)
            d.creator = t.designers.prefix(2).joined(separator: ", ")
            d.publisher = t.publishers.first ?? ""
            d.year = t.year ?? hit.year
            var facts: [String] = []
            if let lo = t.minPlayers, let hi = t.maxPlayers { facts.append(lo == hi ? String(localized: "\(lo) Spieler") : String(localized: "\(lo)–\(hi) Spieler")) }
            if let m = t.playingTime, m > 0 { facts.append(String(localized: "\(m) Min.")) }
            d.genre = facts.joined(separator: " · ")
            d.summary = String(t.description.prefix(600))
            d.coverURL = URL(string: t.image)
            d.source = "BoardGameGeek"
            return d
        }
    }
}
