import Foundation
import ImageIO

/// Einstellen bei eBay über die Inventory-Schnittstelle (Artikel anlegen → Angebot anlegen → veröffentlichen).
/// Braucht neben Client-ID und Secret den RuName und eine einmalige Anmeldung bei eBay.
/// Ungetestet gegen das echte eBay: Fehlermeldungen von eBay werden im Wortlaut angezeigt.
actor EbayListing {
    static let shared = EbayListing()

    /// Bisherige Rechte (Angebote und Konto). Ältere Anmeldungen haben nur diese; sie funktionieren weiter.
    static let baseScopes = "https://api.ebay.com/oauth/api_scope/sell.inventory https://api.ebay.com/oauth/api_scope/sell.account"
    /// Für neue Anmeldungen zusätzlich: Aufrufzahlen (Sell Analytics).
    static let scopes = baseScopes + " https://api.ebay.com/oauth/api_scope/sell.analytics.readonly"
    /// Zieladresse, die im eBay-Entwicklerportal als „Auth accepted URL“ eingetragen wird.
    static let acceptURL = "https://github.com/\(Support.repository)"

    static var clientID: String { Keychain.get("ebayClientID") ?? "" }
    static var clientSecret: String { Keychain.get("ebayClientSecret") ?? "" }
    static var ruName: String { Keychain.get("ebayRuName") ?? "" }
    static var isConfigured: Bool { !clientID.isEmpty && !clientSecret.isEmpty && !ruName.isEmpty }
    static var isConnected: Bool { !(Keychain.get("ebayRefreshToken") ?? "").isEmpty }

    static var marketplace: String { UserDefaults.standard.string(forKey: "ebayMarketplace") ?? "EBAY_DE" }
    static var taxonomyTree: String {
        ["EBAY_DE": "77", "EBAY_AT": "16", "EBAY_CH": "193", "EBAY_GB": "3", "EBAY_US": "0",
         "EBAY_FR": "71", "EBAY_IT": "101", "EBAY_ES": "186"][marketplace] ?? "77"
    }
    static var siteDomain: String {
        ["EBAY_DE": "ebay.de", "EBAY_AT": "ebay.at", "EBAY_CH": "ebay.ch", "EBAY_GB": "ebay.co.uk", "EBAY_US": "ebay.com",
         "EBAY_FR": "ebay.fr", "EBAY_IT": "ebay.it", "EBAY_ES": "ebay.es"][marketplace] ?? "ebay.de"
    }

    private var access: (value: String, expires: Date)?

    // MARK: Anmeldung

    /// Adresse der eBay-Anmeldeseite (wird in der Vorschau geöffnet).
    static var consentURL: URL? {
        var c = URLComponents(string: "https://auth.ebay.com/oauth2/authorize")
        c?.queryItems = [URLQueryItem(name: "client_id", value: clientID),
                         URLQueryItem(name: "response_type", value: "code"),
                         URLQueryItem(name: "redirect_uri", value: ruName),
                         URLQueryItem(name: "scope", value: scopes)]
        return c?.url
    }

    /// Erkennt die Rückleitung nach der Anmeldung und liefert den Code.
    nonisolated static func authCode(from url: URL) -> String? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.host?.hasSuffix("github.com") == true else { return nil }
        return c.queryItems?.first { $0.name == "code" }?.value
    }

    private func basic() -> String { "Basic " + Data("\(Self.clientID):\(Self.clientSecret)".utf8).base64EncodedString() }

    private func form(_ pairs: [(String, String)]) -> Data {
        let allowed = CharacterSet.alphanumerics
        return Data(pairs.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.1)" }.joined(separator: "&").utf8)
    }

    private func tokenRequest(_ pairs: [(String, String)]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://api.ebay.com/identity/v1/oauth2/token")!)
        req.httpMethod = "POST"
        req.setValue(basic(), forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = form(pairs)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw ListingFailure(String(localized: "eBay-Anmeldung abgelehnt: \((json["error_description"] as? String) ?? (json["error"] as? String) ?? "unbekannt")"))
        }
        return json
    }

    func connect(code: String) async throws {
        let j = try await tokenRequest([("grant_type", "authorization_code"), ("code", code), ("redirect_uri", Self.ruName)])
        guard let refresh = j["refresh_token"] as? String else { throw ListingFailure(String(localized: "eBay hat kein Anmelde-Token geliefert.")) }
        Keychain.set(refresh, for: "ebayRefreshToken")
        analyticsAccess = nil
        if let t = j["access_token"] as? String, let e = j["expires_in"] as? Double { access = (t, .now.addingTimeInterval(e - 60)) }
    }

    nonisolated static func disconnect() { Keychain.set("", for: "ebayRefreshToken") }

    private func userToken() async throws -> String {
        if let access, access.expires > .now { return access.value }
        guard let refresh = Keychain.get("ebayRefreshToken"), !refresh.isEmpty else { throw ListingFailure(String(localized: "Nicht bei eBay angemeldet.")) }
        let j = try await tokenRequest([("grant_type", "refresh_token"), ("refresh_token", refresh), ("scope", Self.baseScopes)])
        guard let t = j["access_token"] as? String, let e = j["expires_in"] as? Double else { throw ListingFailure(String(localized: "eBay hat kein Token geliefert.")) }
        access = (t, .now.addingTimeInterval(e - 60))
        return t
    }

    private var analyticsAccess: (value: String, expires: Date)?
    /// Letzter Fehler beim Abruf der Aufrufe (Wortlaut von eBay), zur Anzeige in „Bei eBay online“.
    private(set) var analyticsError: String?
    func lastAnalyticsError() -> String? { analyticsError }

    /// Token mit dem Recht für Aufrufzahlen; nil, wenn die Anmeldung älter ist und das Recht fehlt (dann neu verbinden).
    private func analyticsToken() async -> String? {
        if let a = analyticsAccess, a.expires > .now { return a.value }
        guard let refresh = Keychain.get("ebayRefreshToken"), !refresh.isEmpty else { return nil }
        let j: [String: Any]
        do { j = try await tokenRequest([("grant_type", "refresh_token"), ("refresh_token", refresh), ("scope", Self.scopes)]) }
        catch { analyticsError = error.localizedDescription; return nil }
        guard let t = j["access_token"] as? String, let e = j["expires_in"] as? Double else { return nil }
        analyticsError = nil
        analyticsAccess = (t, .now.addingTimeInterval(e - 60))
        return t
    }

    /// Aufrufe der Angebotsseite in den letzten 89 Tagen (eBay Sell Analytics); nil, wenn nicht abrufbar.
    func views(listingID: String) async -> Int? {
        guard let token = await analyticsToken() else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd"; f.locale = Locale(identifier: "en_US_POSIX")
        // eBay rechnet in US-Zeit: „heute“ wäre dort teils noch Zukunft, also bis gestern abfragen.
        f.timeZone = TimeZone(identifier: "America/Los_Angeles")
        let endDate = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now
        let end = f.string(from: endDate), start = f.string(from: Calendar.current.date(byAdding: .day, value: -88, to: endDate) ?? endDate)
        let filter = "marketplace_ids:{\(Self.marketplace)},listing_ids:{\(listingID)},date_range:[\(start)..\(end)]"
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        let encoded = filter.addingPercentEncoding(withAllowedCharacters: allowed) ?? filter
        guard let url = URL(string: "https://api.ebay.com/sell/analytics/v1/traffic_report?dimension=LISTING&metric=LISTING_VIEWS_TOTAL&filter=\(encoded)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { analyticsError = "Keine Antwort von eBay."; return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            analyticsError = "Aufrufe: HTTP \(code) – " + String(decoding: data.prefix(300), as: UTF8.self)
            return nil
        }
        analyticsError = nil
        let records = j["records"] as? [[String: Any]] ?? []
        guard let first = records.first, let m = (first["metricValues"] as? [[String: Any]])?.first else { return 0 }
        if let v = m["value"] as? Double { return Int(v) }
        if let v = m["value"] as? Int { return v }
        return nil
    }

    private func appToken() async throws -> String {
        let j = try await tokenRequest([("grant_type", "client_credentials"), ("scope", "https://api.ebay.com/oauth/api_scope")])
        guard let t = j["access_token"] as? String else { throw ListingFailure(String(localized: "eBay hat kein Token geliefert.")) }
        return t
    }

    // MARK: Aufrufe

    private func call(_ method: String, _ url: String, token: String, json: Any? = nil, body: Data? = nil,
                      headers: [String: String] = [:], expect: Set<Int> = [200, 201, 204]) async throws -> (Data, HTTPURLResponse) {
        guard let u = URL(string: url) else { throw ListingFailure(String(localized: "Ungültige Adresse.")) }
        var req = URLRequest(url: u, timeoutInterval: 60)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(Self.marketplace, forHTTPHeaderField: "X-EBAY-C-MARKETPLACE-ID")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let json {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("de-DE", forHTTPHeaderField: "Content-Language")
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
        } else if let body { req.httpBody = body }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as! HTTPURLResponse
        guard expect.contains(http.statusCode) else { throw ListingFailure(Self.errorText(data, http.statusCode)) }
        return (data, http)
    }

    private static func errorText(_ data: Data, _ code: Int) -> String {
        if let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let errs = j["errors"] as? [[String: Any]], !errs.isEmpty {
            let texts = errs.compactMap { $0["longMessage"] as? String ?? $0["message"] as? String }
            if !texts.isEmpty {
                var text = String(localized: "eBay (\(code)): ") + texts.joined(separator: " · ")
                if text.contains("not eligible for Business Policy") {
                    text += "\n" + String(localized: "Aktiviere bei eBay unter Verkäufercenter › Konto › Geschäftsrichtlinien die Verkaufsrichtlinien und lege je eine Versand-, Zahlungs- und Rückgaberichtlinie an. Die Freischaltung kann bis zu einem Tag dauern.")
                }
                return text
            }
        }
        return String(localized: "eBay antwortete mit Fehler \(code).")
    }

    private func json(_ d: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:] }

    // MARK: Einstellen

    nonisolated static func conditionValue(_ c: Condition) -> String {
        switch c {
        case .sealed: "NEW"
        case .mint: "LIKE_NEW"
        case .veryGood, .unknown: "USED_VERY_GOOD"
        case .good: "USED_GOOD"
        case .fair, .worn: "USED_ACCEPTABLE"
        }
    }

    struct Published { let listingID: String; let url: URL }

    // MARK: Statistik (Trading API: GetItem)

    struct Stats {
        var status: String          // Active, Completed, Ended …
        var views: Int?
        var watchers: Int?
        var sold: Int
        var price: Double?
        var isActive: Bool { status == "Active" }
    }

    /// Aufrufe und Beobachter eines Angebots. Die Aufrufzahl liefert eBay nur, wenn der Seitenzähler dafür verfügbar ist.
    func stats(listingID: String) async throws -> Stats {
        let token = try await userToken()
        var req = URLRequest(url: URL(string: "https://api.ebay.com/ws/api.dll")!, timeoutInterval: 30)
        req.httpMethod = "POST"
        let site = ["EBAY_DE": "77", "EBAY_AT": "16", "EBAY_CH": "193", "EBAY_GB": "3", "EBAY_US": "0",
                    "EBAY_FR": "71", "EBAY_IT": "101", "EBAY_ES": "186"][Self.marketplace] ?? "77"
        for (k, v) in ["X-EBAY-API-SITEID": site, "X-EBAY-API-COMPATIBILITY-LEVEL": "1193", "X-EBAY-API-CALL-NAME": "GetItem",
                       "X-EBAY-API-IAF-TOKEN": token, "Content-Type": "text/xml"] { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?><GetItemRequest xmlns="urn:ebay:apis:eBLBaseComponents"><ItemID>\(listingID)</ItemID><DetailLevel>ReturnAll</DetailLevel><IncludeWatchCount>true</IncludeWatchCount></GetItemRequest>
        """.utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        let xml = String(decoding: data, as: UTF8.self)
        func tag(_ name: String) -> String? {
            // Der Anfangs-Tag kann Attribute tragen (z. B. <CurrentPrice currencyID="EUR">).
            guard let start = xml.range(of: "<\(name)>") ?? xml.range(of: "<\(name) "),
                  let close = xml.range(of: ">", range: start.lowerBound..<xml.endIndex),
                  let end = xml.range(of: "</\(name)>", range: close.upperBound..<xml.endIndex) else { return nil }
            return String(xml[close.upperBound..<end.lowerBound])
        }
        if tag("Ack")?.hasPrefix("Failure") == true {
            throw ListingFailure(String(localized: "eBay: ") + (tag("LongMessage") ?? tag("ShortMessage") ?? String(localized: "Statistik nicht abrufbar.")))
        }
        let price = tag("CurrentPrice").flatMap { Double($0) }
        var views = tag("HitCount").flatMap { Int($0) }
        if views == nil { views = await self.views(listingID: listingID) }
        return Stats(status: tag("ListingStatus") ?? "", views: views,
                     watchers: tag("WatchCount").flatMap { Int($0) }, sold: tag("QuantitySold").flatMap { Int($0) } ?? 0, price: price)
    }

    private var step = ""

    /// Artikelnummer (SKU) eines Angebots: bei einem Paket die kleinste uid der Mitglieder, damit sie später wieder auffindbar ist.
    nonisolated static func sku(for group: [Item]) -> String {
        let uid = group.map(\.uid).min() ?? ""
        return "regal-" + String(uid.filter { $0.isLetter || $0.isNumber }.prefix(40))
    }

    /// Alle Artikel, die zum selben eBay-Angebot gehören (ein Paket besteht aus mehreren).
    nonisolated static func members(of item: Item, in all: [Item]) -> [Item] {
        guard let id = item.ebayListingID else { return [item] }
        return all.filter { $0.ebayListingID == id }
    }

    /// Beendet das Angebot bei eBay. Liefert false, wenn es dort nicht mehr aktiv war.
    func end(group: [Item]) async throws -> Bool {
        let token = try await userToken()
        let sku = Self.sku(for: group)
        let (d, _) = try await call("GET", "https://api.ebay.com/sell/inventory/v1/offer?sku=\(sku)&marketplace_id=\(Self.marketplace)", token: token, expect: [200, 404])
        let offers = (json(d)["offers"] as? [[String: Any]]) ?? []
        guard let id = offers.first(where: { ($0["status"] as? String) == "PUBLISHED" })?["offerId"] as? String else { return false }
        _ = try await call("POST", "https://api.ebay.com/sell/inventory/v1/offer/\(id)/withdraw", token: token, expect: [200])
        access = nil
        return true
    }
    private var language = "Deutsch"

    func publish(item: Item, draft: ListingDraft, imageData: Data?, language: String = "Deutsch", bundle: [Item] = [], postalCode: String,
                 progress: @escaping @MainActor (String) -> Void) async throws -> Published {
        step = ""
        self.language = language
        do {
            return try await publishSteps(item: item, draft: draft, imageData: imageData, bundle: bundle, postalCode: postalCode, progress: progress)
        } catch let f as ListingFailure where !step.isEmpty {
            throw ListingFailure(f.text + "\n" + String(localized: "Schritt: \(step)"))
        }
    }

    private func publishSteps(item: Item, draft: ListingDraft, imageData: Data?, bundle: [Item], postalCode: String,
                 progress: @escaping @MainActor (String) -> Void) async throws -> Published {
        let token = try await userToken()
        let base = "https://api.ebay.com/sell"
        let mp = Self.marketplace

        step = String(localized: "Versand- und Rückgaberichtlinien prüfen …"); await progress(step)
        // Verkaufsrichtlinien (Business Policies) einmalig aktivieren; ist das Konto schon angemeldet, ändert sich nichts.
        _ = try? await call("POST", "\(base)/account/v1/program/opt_in", token: token,
                            json: ["programType": "SELLING_POLICY_MANAGEMENT"], expect: [200, 201, 204, 409])
        func firstID(_ path: String, _ listKey: String, _ idKey: String, _ name: String) async throws -> String {
            let (d, _) = try await call("GET", "\(base)/account/v1/\(path)?marketplace_id=\(mp)", token: token)
            guard let first = (json(d)[listKey] as? [[String: Any]])?.first, let id = first[idKey] as? String else {
                throw ListingFailure(String(localized: "Bei eBay fehlt eine \(name). Lege sie einmalig im Verkäufercenter unter „Konto › Geschäftsrichtlinien“ an."))
            }
            return id
        }
        let fulfillment = try await firstID("fulfillment_policy", "fulfillmentPolicies", "fulfillmentPolicyId", String(localized: "Versandrichtlinie"))
        let payment = try await firstID("payment_policy", "paymentPolicies", "paymentPolicyId", String(localized: "Zahlungsrichtlinie"))
        let returns = try await firstID("return_policy", "returnPolicies", "returnPolicyId", String(localized: "Rückgaberichtlinie"))

        step = String(localized: "Standort prüfen …"); await progress(step)
        var locationKey: String
        let (ld, _) = try await call("GET", "\(base)/inventory/v1/location", token: token)
        if let k = (json(ld)["locations"] as? [[String: Any]])?.first?["merchantLocationKey"] as? String {
            locationKey = k
        } else {
            guard !postalCode.trimmingCharacters(in: .whitespaces).isEmpty else { throw ListingFailure(String(localized: "Bitte gib deine Postleitzahl an (Standort des Artikels).")) }
            locationKey = "regal-standort"
            let country = String(mp.suffix(2))
            _ = try await call("POST", "\(base)/inventory/v1/location/\(locationKey)", token: token, json: [
                "location": ["address": ["postalCode": postalCode, "country": country]],
                "locationTypes": ["WAREHOUSE"], "name": "Regal", "merchantLocationStatus": "ENABLED"])
        }

        step = String(localized: "Kategorie suchen …"); await progress(step)
        let app = try await appToken()
        let q = draft.title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? draft.title
        let (cd, _) = try await call("GET", "https://api.ebay.com/commerce/taxonomy/v1/category_tree/\(Self.taxonomyTree)/get_category_suggestions?q=\(q)", token: app)
        guard let cat = ((json(cd)["categorySuggestions"] as? [[String: Any]])?.first?["category"] as? [String: Any])?["categoryId"] as? String else {
            throw ListingFailure(String(localized: "eBay hat keine passende Kategorie vorgeschlagen."))
        }

        var imageURLs: [String] = []
        let group = bundle.count > 1 ? bundle.sorted(by: SeriesInfo.inOrder) : [item]
        let covers: [Data] = group.count > 1 ? Array(group.compactMap(\.coverData).prefix(8)) : (imageData.map { [$0] } ?? [])
        if !covers.isEmpty {
            step = String(localized: "Bild hochladen …"); await progress(step)
            for c in covers { imageURLs.append(try await uploadImage(Self.atLeast800px(c), token: token)) }
        }

        step = String(localized: "Artikel anlegen …"); await progress(step)
        let sku = Self.sku(for: group)
        var product: [String: Any] = ["title": draft.title, "description": draft.fullDescription.replacingOccurrences(of: "\n", with: "<br>")]
        if !imageURLs.isEmpty { product["imageUrls"] = imageURLs }
        let code = group.count > 1 ? "" : item.barcode.trimmingCharacters(in: .whitespaces)
        if !code.isEmpty { product[item.kind == .book ? "isbn" : "ean"] = [code] }
        var aspects: [String: [String]] = [:]
        let creators = Set(group.map(\.creator).filter { !$0.isEmpty })
        if creators.count == 1, let c = creators.first { aspects[item.kind == .book ? "Autor" : "Interpret"] = [c] }
        if group.count == 1, item.kind == .book { aspects["Buchtitel"] = [item.title] }
        try await fillRequiredAspects(&aspects, category: cat, item: item, token: app)
        if !aspects.isEmpty { product["aspects"] = aspects }
        _ = try await call("PUT", "\(base)/inventory/v1/inventory_item/\(sku)", token: token, json: [
            "availability": ["shipToLocationAvailability": ["quantity": 1]],
            "condition": Self.conditionValue(draft.condition),
            "product": product])

        step = String(localized: "Angebot anlegen …"); await progress(step)
        // Reste eines früheren, abgebrochenen Versuchs entfernen (ein Artikel kann nur ein Angebot pro Marktplatz haben).
        if let (od, _) = try? await call("GET", "\(base)/inventory/v1/offer?sku=\(sku)&marketplace_id=\(mp)", token: token),
           let offers = json(od)["offers"] as? [[String: Any]] {
            for o in offers where (o["status"] as? String) != "PUBLISHED" {
                if let id = o["offerId"] as? String { _ = try? await call("DELETE", "\(base)/inventory/v1/offer/\(id)", token: token) }
            }
        }
        let (od, _) = try await call("POST", "\(base)/inventory/v1/offer", token: token, json: [
            "sku": sku, "marketplaceId": mp, "format": "FIXED_PRICE", "availableQuantity": 1,
            "categoryId": cat, "listingDescription": draft.fullDescription.replacingOccurrences(of: "\n", with: "<br>"),
            "listingPolicies": ["fulfillmentPolicyId": fulfillment, "paymentPolicyId": payment, "returnPolicyId": returns],
            "merchantLocationKey": locationKey,
            "pricingSummary": ["price": ["value": String(format: "%.2f", draft.price), "currency": mp == "EBAY_GB" ? "GBP" : (mp == "EBAY_US" ? "USD" : (mp == "EBAY_CH" ? "CHF" : "EUR"))]]])
        guard let offerID = json(od)["offerId"] as? String else { throw ListingFailure(String(localized: "eBay hat keine Angebotsnummer geliefert.")) }

        step = String(localized: "Veröffentlichen …"); await progress(step)
        let (pd, _) = try await call("POST", "\(base)/inventory/v1/offer/\(offerID)/publish", token: token, expect: [200])
        guard let listing = json(pd)["listingId"] as? String else { throw ListingFailure(String(localized: "eBay hat keine Artikelnummer geliefert.")) }
        return Published(listingID: listing, url: URL(string: "https://www.\(Self.siteDomain)/itm/\(listing)")!)
    }

    /// Ergänzt Pflicht-Artikelmerkmale der Kategorie (z. B. Sprache, Verlag) aus den Artikeldaten; fehlt etwas, wird es benannt.
    private func fillRequiredAspects(_ aspects: inout [String: [String]], category: String, item: Item, token: String) async throws {
        let (d, _) = try await call("GET", "https://api.ebay.com/commerce/taxonomy/v1/category_tree/\(Self.taxonomyTree)/get_item_aspects_for_category?category_id=\(category)", token: token)
        guard let list = json(d)["aspects"] as? [[String: Any]] else { return }
        let have = Set(aspects.keys.map { $0.lowercased() })
        var missing: [String] = []
        for a in list {
            guard let name = a["localizedAspectName"] as? String,
                  (a["aspectConstraint"] as? [String: Any])?["aspectRequired"] as? Bool == true,
                  !have.contains(name.lowercased()) else { continue }
            let allowed = (a["aspectValues"] as? [[String: Any]])?.compactMap { $0["localizedValue"] as? String } ?? []
            let selectionOnly = (a["aspectConstraint"] as? [String: Any])?["aspectMode"] as? String == "SELECTION_ONLY"
            let n = name.lowercased()
            var value: String?
            if n.contains("sprache") || n == "language" { value = language }
            else if n.contains("verlag") || n.contains("publisher") { value = item.publisher }
            else if n.contains("jahr") || n.contains("year") { value = item.year.map(String.init) }
            else if n.contains("autor") || n.contains("interpret") || n.contains("künstler") || n.contains("author") || n.contains("artist") { value = item.creator }
            else if n.contains("titel") || n.contains("title") { value = item.title }
            else if n.contains("genre") || n.contains("thema") { value = item.genre }
            else if n.contains("seiten") { value = item.pageCount.map(String.init) }
            if var v = value, !v.isEmpty {
                if selectionOnly, !allowed.isEmpty, !allowed.contains(v) {
                    guard let m = allowed.first(where: { $0.localizedCaseInsensitiveContains(v) }) else { missing.append(name); continue }
                    v = m
                }
                aspects[name] = [v]
            } else { missing.append(name) }
        }
        if !missing.isEmpty {
            throw ListingFailure(String(localized: "eBay verlangt für diese Kategorie noch folgende Angaben, die Regal nicht kennt: \(missing.joined(separator: ", ")). Trage sie beim Artikel ein oder lege das Angebot bei eBay selbst an."))
        }
    }

    /// eBay verlangt mindestens 500 Pixel an der längsten Seite. Kleine Cover werden auf 800 Pixel hochgerechnet.
    nonisolated static func atLeast800px(_ data: Data) -> Data {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return data }
        let longest = CGFloat(max(img.width, img.height))
        guard longest < 800 else { return data }
        let scale = 800 / longest
        let w = Int((CGFloat(img.width) * scale).rounded()), h = Int((CGFloat(img.height) * scale).rounded())
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return data }
        ctx.interpolationQuality = CGInterpolationQuality.high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let big = ctx.makeImage() else { return data }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return data }
        CGImageDestinationAddImage(dest, big, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : data
    }

    /// Lädt ein Foto zu eBay hoch (Media API) und liefert die Bildadresse.
    private func uploadImage(_ data: Data, token: String) async throws -> String {
        let boundary = "regal-" + UUID().uuidString
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"cover.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let (_, http) = try await call("POST", "https://apim.ebay.com/commerce/media/v1_beta/image/create_image_from_file", token: token,
                                       body: body, headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"], expect: [200, 201])
        guard let loc = http.value(forHTTPHeaderField: "Location") else { throw ListingFailure(String(localized: "eBay hat das Bild nicht angenommen.")) }
        let (d, _) = try await call("GET", loc, token: token)
        guard let url = json(d)["imageUrl"] as? String else { throw ListingFailure(String(localized: "eBay hat keine Bildadresse geliefert.")) }
        return url
    }
}
