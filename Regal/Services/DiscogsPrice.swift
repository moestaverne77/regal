import Foundation

/// Discogs-Marktplatz über die offizielle API (Token aus den Einstellungen): niedrigstes Angebot und, wenn verfügbar, Preisvorschlag für „Very Good Plus“.
enum DiscogsPrice {
    static let lowName = "Discogs"
    static let vgName = "Discogs VG+"

    private static func get(_ path: String, token: String) async -> Data? {
        guard let url = URL(string: "https://api.discogs.com\(path)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        req.setValue("Regal/1.1 (private collection app for macOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// Release-ID des Artikels; wird bei Bedarf über den Strichcode gesucht und am Artikel gemerkt.
    @MainActor static func releaseID(for item: Item, token: String) async -> Int? {
        if let id = item.discogsID { return id }
        guard !item.barcode.isEmpty,
              let data = await get("/database/search?type=release&barcode=\(item.barcode)", token: token) else { return nil }
        struct R: Decodable { struct H: Decodable { let id: Int }; let results: [H]? }
        guard let id = (try? JSONDecoder().decode(R.self, from: data))?.results?.first?.id else { return nil }
        item.discogsID = id
        return id
    }

    /// Angebote für den Artikel; leer, wenn kein Token oder keine Treffer.
    @MainActor static func offers(for item: Item) async -> [StoredOffer] {
        guard item.kind == .lp || item.kind == .cd,
              let token = Keychain.get("discogsToken"), !token.isEmpty,
              let id = await releaseID(for: item, token: token) else { return [] }
        let page = "https://www.discogs.com/sell/release/\(id)"
        var out: [StoredOffer] = []
        struct Stats: Decodable { struct P: Decodable { let value: Double }; let lowest_price: P? }
        if let d = await get("/marketplace/stats/\(id)?curr_abbr=EUR", token: token),
           let low = (try? JSONDecoder().decode(Stats.self, from: d))?.lowest_price?.value {
            out.append(StoredOffer(name: lowName, price: low, buyback: false, url: page))
        }
        // Preisvorschläge gibt es nur mit eingerichtetem Verkäuferprofil; sonst bleibt es beim niedrigsten Angebot.
        struct Sug: Decodable { let value: Double }
        if let d = await get("/marketplace/price_suggestions/\(id)", token: token),
           let all = try? JSONDecoder().decode([String: Sug].self, from: d),
           let vg = all["Very Good Plus (VG+)"]?.value {
            out.append(StoredOffer(name: vgName, price: vg, buyback: false, url: page))
        }
        return out
    }
}
