import Foundation

/// Holt Ankaufs- und Marktplatzpreise (momox, rebuy, medimops, Booklooker, ZVAB) für einen Artikel und speichert sie am Artikel.
enum OfferFetcher {
    /// Liefert einen Hinweis, wenn momox den Titel nicht ankauft oder nicht antwortet.
    @MainActor @discardableResult
    static func fetch(_ item: Item, step: ((String) -> Void)? = nil) async -> String? {
        func say(_ name: String) { step?(String(localized: "Frage \(name) ab …")) }
        guard !item.barcode.isEmpty || item.discogsID != nil else { return nil }
        var found: [StoredOffer] = []
        var note: String?
        if item.kind == .lp || item.kind == .cd { say("Discogs") }
        found += await DiscogsPrice.offers(for: item)
        if !item.barcode.isEmpty {
        say("momox")
        do {
            if let o = try await MomoxPrice.offer(barcode: item.barcode) {
                found.append(StoredOffer(name: "momox", price: o.price, buyback: true, url: o.url.absoluteString))
            } else { note = String(localized: "kein Ankauf für diesen Titel.") }
        } catch { note = error.localizedDescription }
        for svc in PriceProbe.Service.allCases where svc.applies(to: item.kind) {
            say(svc.name)
            if let r = await PriceProbe.probe(svc, barcode: item.barcode) {
                found.append(StoredOffer(name: svc.name, price: r.price, buyback: svc.isBuyback, url: r.url.absoluteString))
            }
            try? await Task.sleep(for: .milliseconds(800))
        }
        say(KleinanzeigenPrice.name)
        if let k = await KleinanzeigenPrice.offer(for: item) { found.append(k) }
        }
        item.priceOffers = found
        // Beim Preisabruf auch leere Stammdaten (Autor, Jahr, Seitenzahl, Verlag, Genre …) aus den Katalogen ergänzen.
        if UserDefaults.standard.object(forKey: "fetchMetadataWithPrices") as? Bool ?? true {
            step?(String(localized: "Ergänze Stammdaten …"))
            await Enrichment.fillFields(item)
        }
        return note
    }

    /// Wählt aus `items` die Artikel mit Strichcode, deren Preise fehlen oder älter als `maxAge` sind.
    static func stale(_ items: [Item], maxAge: TimeInterval = 24 * 3600) -> [Item] {
        let hasDiscogs = !(Keychain.get("discogsToken") ?? "").isEmpty
        return items.filter { i in
            guard !i.barcode.isEmpty || i.discogsID != nil, i.isOwned || i.forSale else { return false }
            guard let at = i.priceOffersAt else { return true }
            // LPs/CDs ohne Discogs-Preis nachholen (z. B. Abruf von vor dem Discogs-Update).
            if (i.kind == .lp || i.kind == .cd), hasDiscogs, !i.priceOffers.contains(where: { $0.name == DiscogsPrice.lowName }) { return true }
            return Date.now.timeIntervalSince(at) > maxAge
        }
    }
}
