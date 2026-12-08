#if canImport(AppKit)
import AppKit
#endif
import Foundation

/// Merkt sich Angaben, die für alle Inserate gelten (rauch- und tierfreier Haushalt, Sprache).
enum ListingMemory {
    private static let householdKey = "listingHouseholdFlags"
    static let languageKey = "ebayLanguage"
    static let languages = ["Deutsch", "Englisch", "Französisch", "Spanisch", "Italienisch", "Niederländisch", "Mehrsprachig"]

    private static func isHousehold(_ f: String) -> Bool { f.hasPrefix("Aus ") && (f.contains("rauchfrei") || f.contains("tierfrei")) }

    /// Angekreuzte Hinweise eines Artikels; ein Artikel ohne eigene Angaben startet mit den zuletzt gemerkten Haushalts-Hinweisen.
    static func initialFlaws(for item: Item) -> Set<String> {
        if !item.saleFlawsRaw.isEmpty || !item.saleNote.isEmpty { return Set(item.saleFlawsRaw.split(separator: "|").map(String.init)) }
        return Set((UserDefaults.standard.string(forKey: householdKey) ?? "").split(separator: "|").map(String.init))
    }

    static func remember(_ flaws: Set<String>) {
        UserDefaults.standard.set(flaws.filter(isHousehold).sorted().joined(separator: "|"), forKey: householdKey)
    }
}

struct ListingFailure: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

/// Entwurf für ein Inserat: Text, Preis und Zustand lassen sich vor dem Einstellen ändern.
struct ListingDraft {
    var title: String
    var description: String
    var price: Double
    var condition: Condition
    /// Zustand im Detail (Mängel, Hinweise), wird an die Beschreibung angehängt.
    var details = ""

    /// Beschreibung samt Zustandsdetails, so wie sie veröffentlicht wird.
    var fullDescription: String {
        let d = details.trimmingCharacters(in: .whitespacesAndNewlines)
        return d.isEmpty ? description : description + "\n\n" + d
    }

    var priceText: String { String(format: "%.2f", price).replacingOccurrences(of: ".", with: ",") }
    /// Alles zusammen für die Zwischenablage (Titel, Preis, Zustand, Beschreibung).
    var clipboardText: String {
        String(localized: "\(title)\n\nPreis: \(priceText) €\nZustand: \(ListingBuilder.conditionText(condition))\n\n\(fullDescription)")
    }
}

enum ListingBuilder {
    /// Übernimmt einen geänderten Zustand in die Zeile „Zustand: …“ der Beschreibung (hat der Nutzer sie umgeschrieben, bleibt der Text unverändert).
    static func updateCondition(in text: String, from old: Condition, to new: Condition) -> String {
        let oldLine = String(localized: "Zustand: \(conditionText(old)).")
        let newLine = String(localized: "Zustand: \(conditionText(new)).")
        return text.replacingOccurrences(of: oldLine, with: newLine)
    }

    static func conditionText(_ c: Condition) -> String {
        switch c {
        case .unknown: String(localized: "gebraucht")
        case .sealed: String(localized: "neu, originalverpackt")
        case .mint: String(localized: "neuwertig")
        case .veryGood: String(localized: "sehr gut")
        case .good: String(localized: "gut")
        case .fair: String(localized: "akzeptabel, Gebrauchsspuren")
        case .worn: String(localized: "stark gebraucht")
        }
    }

    /// Häufige Hinweise und Mängel je Medium zum Anklicken.
    static func flawOptions(for kind: MediaKind) -> [String] {
        let tail = ["Aus rauchfreiem Haushalt", "Aus tierfreiem Haushalt"]
        switch kind {
        case .book:
            return ["Eselsohren / Knicke", "Notizen oder Widmung", "Unterstreichungen", "Flecken / Wasserschaden", "Vergilbte Seiten",
                    "Knickspuren am Rücken", "Schutzumschlag beschädigt", "Schutzumschlag fehlt", "Stempel / Namenseintrag"] + tail
        case .lp:
            return ["Kratzer auf der Platte", "Knistern / Rauschen", "Sprünge beim Abspielen", "Ringwear am Cover", "Einrisse am Cover",
                    "Beschriftung / Stempel", "Innenhülle fehlt", "Beilage fehlt", "Abgespielt und einwandfrei getestet"] + tail
        case .cd:
            return ["Kratzer auf der CD", "Booklet fehlt", "Booklet beschädigt", "Hülle gebrochen", "Beschriftung / Stempel",
                    "Abgespielt und einwandfrei getestet"] + tail
        case .dvd, .bluray, .game, .boardgame:
            return ["Kratzer auf dem Datenträger", "Hülle beschädigt", "Anleitung fehlt", "Beileger fehlt", "Teile fehlen",
                    "Läuft einwandfrei (getestet)"] + tail
        default:
            return ["Gebrauchsspuren", "Kratzer", "Verfärbungen", "Teile fehlen"] + tail
        }
    }

    static func draft(for item: Item, price: Double?) -> ListingDraft {
        let condition = item.condition == .unknown ? .veryGood : item.condition
        var lines: [String] = []
        lines.append(item.creator.isEmpty ? item.title : "\(item.title) – \(item.creator)")
        var facts: [String] = [item.kind.singular]
        if !item.publisher.isEmpty { facts.append(item.publisher) }
        if let y = item.year { facts.append(String(y)) }
        if item.kind == .book, let p = item.pageCount { facts.append(String(localized: "\(p) Seiten")) }
        lines.append(facts.joined(separator: " · "))
        if !item.barcode.isEmpty { lines.append((item.kind == .book ? "ISBN " : "EAN ") + item.barcode) }
        lines.append(String(localized: "Zustand: \(conditionText(condition))."))
        if !item.summary.isEmpty { lines.append(String(item.summary.prefix(400))) }
        lines.append(String(localized: "Privatverkauf, daher keine Garantie und keine Rücknahme. Versand möglich."))
        let title = item.creator.isEmpty ? item.title : "\(item.title) – \(item.creator)"
        return ListingDraft(title: String(title.prefix(80)), description: lines.joined(separator: "\n\n"),
                            price: price ?? item.valueMedian ?? 0, condition: condition)
    }

    /// Entwurf für mehrere Artikel, die zusammen als ein Paket verkauft werden (z. B. eine Buchreihe).
    static func bundleDraft(for items: [Item], price: Double?) -> ListingDraft {
        let list = items.sorted(by: SeriesInfo.inOrder)
        let n = list.count
        let noun = Set(list.map(\.kind)).count == 1 ? list[0].kind.title : String(localized: "Artikel")
        let series = Set(list.map(\.series).filter { !$0.isEmpty })
        let creators = Set(list.map(\.creator).filter { !$0.isEmpty })
        let title: String
        if series.count == 1, let s = series.first { title = String(localized: "\(s) – \(n) \(noun) im Paket") }
        else if creators.count == 1, let c = creators.first { title = String(localized: "\(c) – \(n) \(noun) im Paket") }
        else { title = String(localized: "Paket: \(n) \(noun)") }
        // Schlechtester angegebener Zustand gilt für das ganze Paket.
        let known = list.map(\.condition).filter { $0 != .unknown }
        let condition = known.max { (Condition.allCases.firstIndex(of: $0) ?? 0) < (Condition.allCases.firstIndex(of: $1) ?? 0) } ?? .veryGood
        var lines: [String] = [String(localized: "Paket aus \(n) Titeln, nur zusammen abzugeben:")]
        lines.append(list.map { i in
            var l = "• " + i.title
            if !i.creator.isEmpty { l += " – " + i.creator }
            if let y = i.year { l += " (\(y))" }
            return l
        }.joined(separator: "\n"))
        lines.append(String(localized: "Zustand: \(conditionText(condition))."))
        lines.append(String(localized: "Privatverkauf, daher keine Garantie und keine Rücknahme. Versand möglich."))
        let sum = list.compactMap(\.valueMedian).reduce(0, +)
        return ListingDraft(title: String(title.prefix(80)), description: lines.joined(separator: "\n\n"),
                            price: price ?? sum, condition: condition)
    }

    /// Strichcodes zum Einfügen bei Ankaufsportalen (rebuy, momox), eine pro Zeile.
    static func barcodeList(_ items: [Item]) -> String {
        items.map { $0.barcode.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func copy(_ text: String) {
        Clipboard.copy(text)
    }
}

// MARK: Discogs

/// Legt über die Discogs-Marktplatz-Schnittstelle einen Eintrag im eigenen Inventar an.
enum DiscogsListing {
    struct Created { let id: Int; let url: URL }

    static func condition(_ c: Condition) -> String {
        switch c {
        case .sealed: "Mint (M)"
        case .mint: "Near Mint (NM or M-)"
        case .veryGood, .unknown: "Very Good Plus (VG+)"
        case .good: "Very Good (VG)"
        case .fair: "Good (G)"
        case .worn: "Fair (F)"
        }
    }

    static var isConfigured: Bool { !(Keychain.get("discogsToken") ?? "").isEmpty }

    /// Entwürfe haben keine öffentliche Seite; sie stehen in der Inventarverwaltung des Verkäufers.
    static func pageURL(id: Int, draft: Bool) -> URL {
        URL(string: draft ? "https://www.discogs.com/sell/manage" : "https://www.discogs.com/sell/item/\(id)")!
    }

    static let mediaGrades = ["Mint (M)", "Near Mint (NM or M-)", "Very Good Plus (VG+)", "Very Good (VG)", "Good Plus (G+)", "Good (G)", "Fair (F)", "Poor (P)"]
    static let sleeveGrades = mediaGrades + ["Generic", "Not Graded", "No Cover"]

    struct Extras {
        var media = "Very Good Plus (VG+)", sleeve = "Very Good Plus (VG+)"
        var allowOffers = false
        var location = ""
        var weight: Int?          // Gramm
        var comments: String? = nil
    }

    static func create(releaseID: Int, draft: ListingDraft, publish: Bool, extras: Extras? = nil) async throws -> Created {
        guard let token = Keychain.get("discogsToken"), !token.isEmpty else { throw ListingFailure(String(localized: "Discogs-Token fehlt (Einstellungen).")) }
        var req = URLRequest(url: URL(string: "https://api.discogs.com/marketplace/listings")!)
        req.httpMethod = "POST"
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        req.setValue("Regal/1.0 (private collection app for macOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let cond = condition(draft.condition)
        var body: [String: Any] = [
            "release_id": releaseID,
            "condition": extras?.media ?? cond,
            "sleeve_condition": extras?.sleeve ?? cond,
            "price": (draft.price * 100).rounded() / 100,
            "comments": extras?.comments ?? draft.fullDescription,
            "status": publish ? "For Sale" : "Draft",
            "allow_offers": extras?.allowOffers ?? false,
        ]
        if let l = extras?.location, !l.isEmpty { body["location"] = l }
        if let w = extras?.weight, w > 0 { body["weight"] = w }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard code == 201 || code == 200, let id = json?["listing_id"] as? Int else {
            let msg = json?["message"] as? String ?? String(localized: "Code \(code)")
            throw ListingFailure(String(localized: "Discogs hat den Eintrag abgelehnt: \(msg)"))
        }
        return Created(id: id, url: URL(string: "https://www.discogs.com/sell/item/\(id)")!)
    }

    // MARK: Verwalten

    struct Status { let status: String; let price: Double?
        var isActive: Bool { status == "For Sale" }
        var isDraft: Bool { status == "Draft" } }

    private static func request(_ path: String, method: String = "GET") throws -> URLRequest {
        guard let token = Keychain.get("discogsToken"), !token.isEmpty else { throw ListingFailure(String(localized: "Discogs-Token fehlt (Einstellungen).")) }
        var req = URLRequest(url: URL(string: "https://api.discogs.com\(path)")!)
        req.httpMethod = method
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        req.setValue("Regal/1.1 (private collection app for macOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 25
        return req
    }

    /// Stand eines Inserats; nil, wenn es bei Discogs nicht mehr existiert (gelöscht oder verkauft und entfernt).
    static func status(id: Int) async throws -> Status? {
        let (data, resp) = try await URLSession.shared.data(for: request("/marketplace/listings/\(id)?curr_abbr=EUR"))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard code == 200, let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ListingFailure(String(localized: "Discogs antwortete mit Code \(code)."))
        }
        let price = ((j["price"] as? [String: Any])?["value"] as? Double)
        return Status(status: j["status"] as? String ?? "", price: price)
    }

    /// Nimmt das Inserat bei Discogs heraus.
    static func delete(id: Int) async throws {
        let (_, resp) = try await URLSession.shared.data(for: request("/marketplace/listings/\(id)", method: "DELETE"))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 204 || code == 404 else { throw ListingFailure(String(localized: "Discogs konnte das Inserat nicht beenden (Code \(code)).")) }
    }

    struct Sale { let listingID: Int; let price: Double?; let buyer: String; let date: Date? }

    /// Bestellungen der letzten Zeit (bezahlt oder weiter), je verkauftem Inserat ein Eintrag.
    static func recentSales() async throws -> [Sale] {
        let (data, resp) = try await URLSession.shared.data(for: request("/marketplace/orders?per_page=100&sort=created&sort_order=desc"))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let orders = j["orders"] as? [[String: Any]] else {
            throw ListingFailure(String(localized: "Discogs antwortete mit Code \(code)."))
        }
        let iso = ISO8601DateFormatter()
        var out: [Sale] = []
        for o in orders {
            let st = o["status"] as? String ?? ""
            if st.hasPrefix("Cancelled") || st == "Merged" { continue }
            let buyer = (o["buyer"] as? [String: Any])?["username"] as? String ?? ""
            let date = (o["created"] as? String).flatMap { iso.date(from: $0) }
            for it in (o["items"] as? [[String: Any]]) ?? [] {
                guard let id = it["id"] as? Int else { continue }
                let price = (it["price"] as? [String: Any])?["value"] as? Double
                out.append(Sale(listingID: id, price: price, buyer: buyer, date: date))
            }
        }
        return out
    }
}
