import Foundation
import Security

/// Alle Zugangsdaten liegen in EINEM Schlüsselbund-Eintrag (JSON) und werden nur gelegentlich gelesen.
/// So fragt macOS höchstens einmal statt für jeden Schlüssel einzeln nach dem Passwort.
///
/// Der Eintrag wird – wenn möglich – als synchronisierbar gespeichert: Er wandert dann über den iCloud-Schlüsselbund
/// (Ende-zu-Ende verschlüsselt) auf die anderen Geräte derselben Apple-ID. Geht das nicht (z. B. Mac-Build ohne
/// Provisioning-Profil oder iCloud-Schlüsselbund aus), bleibt der Eintrag wie bisher nur auf diesem Gerät.
enum Keychain {
    private static let service = "de.moestaverne.Regal"
    private static let bundleAccount = "bundle"
    private static let legacyKeys = ["discogsToken", "ebayClientID", "ebayClientSecret", "googleCSEKey", "googleCSEID",
                                     "twitchClientID", "twitchClientSecret"]
    nonisolated(unsafe) private static var cache: [String: String]?
    nonisolated(unsafe) private static var cacheDate = Date.distantPast
    nonisolated(unsafe) private static var syncedOK = false
    private static let lock = NSLock()
    /// Wie oft ein synchronisierter Eintrag neu gelesen wird (damit Änderungen vom anderen Gerät ankommen).
    private static let refreshInterval: TimeInterval = 20

    /// Lokaler Eintrag (nur dieses Gerät), wie in früheren Versionen.
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Synchronisierbarer Eintrag. Auf dem Mac nur im modernen Schlüsselbund möglich.
    private static func syncQuery(_ account: String) -> [String: Any] {
        var q = query(account)
        q[kSecAttrSynchronizable as String] = true
        #if os(macOS)
        q[kSecUseDataProtectionKeychain as String] = true
        #endif
        return q
    }

    private static func string(from q: [String: Any]) -> String? {
        var q = q
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func readLocal(_ account: String) -> String? { string(from: query(account)) }
    private static func readSynced(_ account: String) -> String? { string(from: syncQuery(account)) }

    private static func writeLocal(_ value: String, _ account: String) {
        let base = query(account)
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    /// true, wenn der Eintrag als synchronisierbar gespeichert werden konnte.
    private static func writeSynced(_ value: String, _ account: String) -> Bool {
        let data = Data(value.utf8)
        if SecItemUpdate(syncQuery(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess {
            return true
        }
        var add = syncQuery(account)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func decode(_ json: String?) -> [String: String]? {
        guard let json else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))
    }

    private static func loaded() -> [String: String] {
        if let cache, !syncedOK || Date.now.timeIntervalSince(cacheDate) < refreshInterval { return cache }
        // 1. Synchronisierter Eintrag (auch von anderen Geräten).
        if let d = decode(readSynced(bundleAccount)) {
            syncedOK = true
            cache = d
            cacheDate = .now
            return d
        }
        if let cache { cacheDate = .now; return cache }
        // 2. Lokaler Eintrag oder frühere Einzel-Einträge; wird nach Möglichkeit in den synchronisierten übernommen.
        var dict: [String: String] = [:]
        if let d = decode(readLocal(bundleAccount)) {
            dict = d
        } else {
            for key in legacyKeys { if let v = readLocal(key), !v.isEmpty { dict[key] = v } }
            if !dict.isEmpty { legacyKeys.forEach { SecItemDelete(query($0) as CFDictionary) } }
        }
        cache = dict
        cacheDate = .now
        if !dict.isEmpty { save(dict) }
        return dict
    }

    private static func save(_ dict: [String: String]) {
        guard let d = try? JSONEncoder().encode(dict), let s = String(data: d, encoding: .utf8) else { return }
        if writeSynced(s, bundleAccount) {
            syncedOK = true
            SecItemDelete(query(bundleAccount) as CFDictionary)   // alte, nur lokale Kopie entfernen
        } else {
            syncedOK = false
            writeLocal(s, bundleAccount)
        }
    }

    static func get(_ key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return loaded()[key]
    }

    static func set(_ value: String, for key: String) {
        lock.lock(); defer { lock.unlock() }
        var dict = loaded()
        if value.isEmpty { dict.removeValue(forKey: key) } else { dict[key] = value }
        cache = dict
        cacheDate = .now
        save(dict)
    }

    /// Werden die Zugangsdaten über den iCloud-Schlüsselbund auf andere Geräte übertragen?
    static var isSynced: Bool {
        lock.lock(); defer { lock.unlock() }
        _ = loaded()
        return syncedOK
    }
}

enum ValueSources {
    /// Mindestens ein Preisdienst ist eingerichtet.
    static var isConfigured: Bool {
        let discogs = !(Keychain.get("discogsToken") ?? "").isEmpty
        let ebay = !(Keychain.get("ebayClientID") ?? "").isEmpty && !(Keychain.get("ebayClientSecret") ?? "").isEmpty
        return discogs || ebay
    }
}

struct ValueEstimate {
    var low: Double, median: Double, high: Double
    var count: Int
    var source: String
}

enum ValueError: LocalizedError {
    case notConfigured, noResults, http(Int), auth
    var errorDescription: String? {
        switch self {
        case .notConfigured: String(localized: "Kein Preisdienst eingerichtet. Trage Discogs-Token oder eBay-Zugang in den Einstellungen ein.")
        case .noResults: String(localized: "Keine passenden eBay-Angebote gefunden.")
        case .http(let c): String(localized: "eBay antwortete mit Fehler \(c).")
        case .auth: String(localized: "eBay-Anmeldung fehlgeschlagen. Prüfe Client-ID und Secret.")
        }
    }
}

/// Schätzt den Marktwert aus aktiven eBay-Angeboten (Browse API, Application-Token).
/// Verkaufte Artikel liefert eBay nur über die eingeschränkte Marketplace-Insights-API,
/// deshalb sind die Zahlen Angebotspreise und keine Verkaufspreise.
actor EbayValueService {
    static let shared = EbayValueService()
    private var token: (value: String, expires: Date)?

    /// Discogs-Marktplatz: niedrigster aktueller Angebotspreis eines Releases.
    private func discogsFloor(releaseID: Int) async -> ValueEstimate? {
        guard let token = Keychain.get("discogsToken"), !token.isEmpty,
              var req = URL(string: "https://api.discogs.com/marketplace/stats/\(releaseID)?curr_abbr=EUR").map({ URLRequest(url: $0) })
        else { return nil }
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        req.setValue("Regal/1.0 (private collection app for macOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        struct R: Decodable {
            struct P: Decodable { let value: Double }
            let lowest_price: P?
            let num_for_sale: Int?
        }
        guard let r = try? JSONDecoder().decode(R.self, from: data), let low = r.lowest_price?.value else { return nil }
        return ValueEstimate(low: low, median: low, high: low, count: r.num_for_sale ?? 1, source: String(localized: "Discogs (günstigstes Angebot)"))
    }

    /// Alle Preisquellen nebeneinander (Discogs-Mindestpreis und eBay-Angebote), für den Preisvergleich.
    func quotes(title: String, creator: String, barcode: String, discogsID: Int?) async -> [ValueEstimate] {
        var result: [ValueEstimate] = []
        if let discogsID, let d = await discogsFloor(releaseID: discogsID) { result.append(d) }
        if let id = Keychain.get("ebayClientID"), let secret = Keychain.get("ebayClientSecret"), !id.isEmpty, !secret.isEmpty,
           let bearer = try? await accessToken(id: id, secret: secret) {
            let marketplace = UserDefaults.standard.string(forKey: "ebayMarketplace") ?? "EBAY_DE"
            var prices: [Double] = []
            if !barcode.isEmpty { prices = (try? await fetchPrices(["gtin": barcode], bearer, marketplace)) ?? [] }
            if prices.count < 3 {
                prices = (try? await fetchPrices(["q": "\(title) \(creator)".trimmingCharacters(in: .whitespaces)], bearer, marketplace)) ?? []
            }
            if prices.count >= 2 {
                prices.sort()
                result.append(ValueEstimate(low: percentile(prices, 0.25), median: percentile(prices, 0.5),
                                            high: percentile(prices, 0.75), count: prices.count, source: String(localized: "eBay-Angebote")))
            }
        }
        return result
    }

    func estimate(title: String, creator: String, barcode: String, discogsID: Int?,
                  status: (@MainActor (String) -> Void)? = nil) async throws -> ValueEstimate {
        if let discogsID {
            await status?(String(localized: "Discogs-Marktplatz"))
            if let d = await discogsFloor(releaseID: discogsID) { return d }
        }
        guard let id = Keychain.get("ebayClientID"), let secret = Keychain.get("ebayClientSecret"),
              !id.isEmpty, !secret.isEmpty else { throw ValueError.notConfigured }
        let bearer = try await accessToken(id: id, secret: secret)
        let marketplace = UserDefaults.standard.string(forKey: "ebayMarketplace") ?? "EBAY_DE"

        var prices: [Double] = []
        if !barcode.isEmpty { await status?(String(localized: "eBay (Strichcode)")); prices = try await fetchPrices(["gtin": barcode], bearer, marketplace) }
        if prices.count < 3 {
            await status?(String(localized: "eBay (Titel und Autor)"))
            prices = try await fetchPrices(["q": "\(title) \(creator)".trimmingCharacters(in: .whitespaces)], bearer, marketplace)
        }
        guard prices.count >= 2 else { throw ValueError.noResults }
        prices.sort()
        return ValueEstimate(low: percentile(prices, 0.25), median: percentile(prices, 0.5),
                             high: percentile(prices, 0.75), count: prices.count, source: "eBay-Angebote")
    }

    private func fetchPrices(_ params: [String: String], _ bearer: String, _ marketplace: String) async throws -> [Double] {
        var c = URLComponents(string: "https://api.ebay.com/buy/browse/v1/item_summary/search")!
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) } + [URLQueryItem(name: "limit", value: "50")]
        var req = URLRequest(url: c.url!)
        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        req.setValue(marketplace, forHTTPHeaderField: "X-EBAY-C-MARKETPLACE-ID")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ValueError.http(status) }
        struct R: Decodable { struct S: Decodable { struct P: Decodable { let value: String; let currency: String }; let price: P? }; let itemSummaries: [S]? }
        let r = try JSONDecoder().decode(R.self, from: data)
        return (r.itemSummaries ?? []).compactMap { $0.price }.filter { $0.currency == "EUR" }.compactMap { Double($0.value) }
    }

    private func accessToken(id: String, secret: String) async throws -> String {
        if let token, token.expires > .now { return token.value }
        var req = URLRequest(url: URL(string: "https://api.ebay.com/identity/v1/oauth2/token")!)
        req.httpMethod = "POST"
        req.setValue("Basic " + Data("\(id):\(secret)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("grant_type=client_credentials&scope=https%3A%2F%2Fapi.ebay.com%2Foauth%2Fapi_scope".utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw ValueError.auth }
        struct T: Decodable { let access_token: String; let expires_in: Double }
        let t = try JSONDecoder().decode(T.self, from: data)
        token = (t.access_token, .now.addingTimeInterval(t.expires_in - 60))
        return t.access_token
    }

    private func percentile(_ s: [Double], _ p: Double) -> Double {
        let idx = p * Double(s.count - 1)
        let lo = Int(idx.rounded(.down)), hi = Int(idx.rounded(.up))
        return s[lo] + (s[hi] - s[lo]) * (idx - Double(lo))
    }
}

extension Item {
    /// Quelle für einen selbst eingetragenen Wert (Kennung, wird nicht übersetzt gespeichert).
    static let manualValueSource = "manual"
    var hasManualValue: Bool { valueSource == Item.manualValueSource }

    /// Selbst eingetragener Wert; ersetzt die Schätzung und wird beim Aktualisieren nicht überschrieben.
    var manualValue: Double? {
        get { hasManualValue ? valueMedian : nil }
        set {
            if let v = newValue {
                valueLow = v; valueMedian = v; valueHigh = v
                valueCount = 1; valueSource = Item.manualValueSource; valueUpdatedAt = .now
            } else if hasManualValue {
                valueLow = nil; valueMedian = nil; valueHigh = nil
                valueCount = nil; valueSource = ""; valueUpdatedAt = nil
            }
        }
    }

    /// Gibt eine Fehlermeldung zurück oder nil bei Erfolg.
    @MainActor
    func refreshValue(status: (@MainActor (String) -> Void)? = nil) async -> String? {
        if hasManualValue { return nil }
        do {
            let e = try await EbayValueService.shared.estimate(title: title, creator: creator, barcode: barcode, discogsID: discogsID, status: status)
            valueLow = e.low; valueMedian = e.median; valueHigh = e.high
            valueCount = e.count; valueSource = e.source; valueUpdatedAt = .now
            let day = Calendar.current.startOfDay(for: .now)
            if let today = snapshots.first(where: { $0.date == day }) {
                today.median = e.median
            } else {
                modelContext?.insert(ValueSnapshot(item: self, date: day, median: e.median))
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
