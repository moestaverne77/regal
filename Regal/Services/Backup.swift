#if canImport(AppKit)
import AppKit
#endif
import CommonCrypto
import CryptoKit
import Security
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .html, .pdf, .plainText] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

// MARK: JSON-Backup (vollständig, inkl. Cover und Verleih)

private struct BackupFile: Codable {
    var version = 1
    var items: [BackupItem]
    /// Zugänge (API-Schlüssel, eBay-Anmeldung …); nur in verschlüsselten Backups.
    var credentials: [String: String]?
    /// Selbst angelegte Regale.
    var shelves: [BackupShelf]?
    /// Einstellungen der App (ohne gerätespezifische wie iCloud-Schalter und Backup-Ordner).
    var settings: [String: BackupSetting]?
}
private struct BackupShelf: Codable {
    var uid: String, name: String, symbol: String, matchAll: Bool, rulesJSON: String, createdAt: Date
}
private struct BackupSnapshot: Codable { var date: Date, median: Double }
private struct BackupSetting: Codable {
    var type: String      // bool, int, double, string, data
    var value: String
}
private struct BackupLoan: Codable {
    var uid: String, contactName: String, contactID: String?, lentAt: Date, dueAt: Date?, returnedAt: Date?
}
private struct BackupItem: Codable {
    var uid: String, title: String, kind: String, creator: String, genre: String, publisher: String
    var barcode: String, discogsID: Int?, year: Int?, pageCount: Int?, summary: String, notes: String
    var addedAt: Date, condition: String, purchasePrice: Double?, purchaseDate: Date?, location: String
    var tags: String, status: String, rating: Int, isWishlist: Bool, forSale: Bool
    var valueMedian: Double?, valueUpdatedAt: Date?, cover: Data?
    var manualOrder: Double?
    var soldAt: Date?, soldPrice: Double?, soldTo: String?, trashedAt: Date?
    var sourceURL: String?, wishPrice: Double?
    var language: String?, tracklist: String?
    var series: String?, seriesNumber: Double?, startedAt: Date?, finishedAt: Date?, review: String?
    var isBorrowed: Bool?, borrowedFrom: String?, borrowedAt: Date?, borrowedDue: Date?
    var ebayListingID: String?, ebayStatus: String?, ebayViews: Int?, ebayWatchers: Int?, ebayPrice: Double?, ebayCheckedAt: Date?, priceOffers: String?, priceOffersAt: Date?
    var loans: [BackupLoan]
    // Ergänzt (ältere Backups haben diese Felder nicht)
    var discogsListingID: Int?
    var saleFlaws: String?, saleNote: String?
    var foundPrice: Double?, foundPriceAt: Date?
    var valueLow: Double?, valueHigh: Double?, valueCount: Int?, valueSource: String?
    var snapshots: [BackupSnapshot]?
}

enum Backup {
    /// Schlüsselbund-Einträge, die in ein verschlüsseltes Backup kommen.
    static let credentialKeys = ["discogsToken", "twitchClientID", "twitchClientSecret", "rawgKey", "bggToken",
                                 "ebayClientID", "ebayClientSecret", "ebayRuName", "ebayRefreshToken",
                                 "googleCSEKey", "googleCSEID", "momoxUser", "momoxPassword",
                                 "tmdbKey", "rebrickableKey", "comicVineKey"]
    static let passwordKey = "backupPassword"

    /// Kennwort für Backups (Schlüsselbund); leer = keine Verschlüsselung.
    static var storedPassword: String? {
        let p = Keychain.get(passwordKey) ?? ""
        return p.isEmpty ? nil : p
    }

    /// Das Backup, wie es gespeichert wird: mit Kennwort verschlüsselt und inkl. Zugängen, sonst nur die Sammlung.
    static func exportData(_ items: [Item], covers: Bool = true) throws -> Data {
        guard let password = storedPassword else { return try exportJSON(items, covers: covers, complete: true) }
        return try BackupCrypto.encrypt(try exportJSON(items, covers: covers, credentials: true, complete: true), password: password)
    }

    /// Einstellungen, die auf jedem Gerät gleich gelten (nicht: iCloud-Schalter, Backup-Ordner, Kopplungscode, Zeitstempel).
    static let settingKeys = ["appLanguage", "autoRefreshBatch", "autoRefreshDays", "autoRefreshValues", "autoUpdateCheck",
        "coverShowFull", "detail3D", "discogsAllowOffers", "discogsLocation", "discogsWeight", "ebayMarketplace",
        "ebayOnlineDescending", "ebayOnlineOrder", "ebayPostalCode", "ebayLanguage", "listingHouseholdFlags",
        "exportCustomBody", "exportCustomExt", "exportGroup", "exportOrder", "exportScope", "exportTemplateID",
        "fetchMetadataWithPrices", "insuranceAddress", "insuranceByValue", "insuranceHolder", "insuranceMinValue",
        "insurancePhotos", "iosLayout", "iosPromoHidden", "iosSort", "labelBorder", "labelCode", "labelCreator",
        "labelLayout", "labelLocation", "labelMode", "labelScope", "macPromoHidden", "rapidScan",
        "setupAssistantShown", "setupButtonHidden", "setupManualDone", "shelfLayout", "sortKey", "tableVisibleColumns",
        "shelfZoom", "sidebarHidden", "sidebarNewKinds1"]

    private static func collectSettings() -> [String: BackupSetting] {
        var out: [String: BackupSetting] = [:]
        for k in settingKeys {
            guard let obj = UserDefaults.standard.object(forKey: k) else { continue }
            if let n = obj as? NSNumber {
                if CFGetTypeID(n) == CFBooleanGetTypeID() { out[k] = BackupSetting(type: "bool", value: n.boolValue ? "1" : "0") }
                else if CFNumberIsFloatType(n as CFNumber) { out[k] = BackupSetting(type: "double", value: String(n.doubleValue)) }
                else { out[k] = BackupSetting(type: "int", value: String(n.int64Value)) }
            } else if let s = obj as? String { out[k] = BackupSetting(type: "string", value: s) }
            else if let d = obj as? Data { out[k] = BackupSetting(type: "data", value: d.base64EncodedString()) }
        }
        return out
    }

    /// Setzt die Einstellungen aus dem Backup; liefert die Anzahl.
    @discardableResult
    static func restoreSettings(_ data: Data) -> Int {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let file = try? dec.decode(BackupFile.self, from: data), let settings = file.settings else { return 0 }
        var n = 0
        for (k, s) in settings where settingKeys.contains(k) {
            switch s.type {
            case "bool": UserDefaults.standard.set(s.value == "1", forKey: k)
            case "int": if let v = Int64(s.value) { UserDefaults.standard.set(Int(v), forKey: k) } else { continue }
            case "double": if let v = Double(s.value) { UserDefaults.standard.set(v, forKey: k) } else { continue }
            case "string": UserDefaults.standard.set(s.value, forKey: k)
            case "data": if let v = Data(base64Encoded: s.value) { UserDefaults.standard.set(v, forKey: k) } else { continue }
            default: continue
            }
            n += 1
        }
        return n
    }

    /// Eigene Regale, die es (per uid) noch nicht gibt; liefert die Anzahl.
    @MainActor @discardableResult
    static func restoreShelves(_ data: Data, into context: ModelContext) -> Int {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let file = try? dec.decode(BackupFile.self, from: data), let shelves = file.shelves else { return 0 }
        let known = Set(((try? context.fetch(FetchDescriptor<SmartShelf>())) ?? []).map(\.uid))
        var n = 0
        for b in shelves where !known.contains(b.uid) {
            let s = SmartShelf(name: b.name)
            s.uid = b.uid; s.symbol = b.symbol; s.matchAll = b.matchAll; s.rulesJSON = b.rulesJSON; s.createdAt = b.createdAt
            context.insert(s); n += 1
        }
        return n
    }

    static func exportJSON(_ items: [Item], covers: Bool = true, credentials: Bool = false, complete: Bool = false) throws -> Data {
        var creds: [String: String]?
        if credentials {
            creds = [:]
            for k in credentialKeys { if let v = Keychain.get(k), !v.isEmpty { creds?[k] = v } }
        }
        var file = BackupFile(items: items.map { i in
            BackupItem(uid: i.uid, title: i.title, kind: i.kindRaw, creator: i.creator, genre: i.genre, publisher: i.publisher,
                       barcode: i.barcode, discogsID: i.discogsID, year: i.year, pageCount: i.pageCount, summary: i.summary,
                       notes: i.notes, addedAt: i.addedAt, condition: i.conditionRaw, purchasePrice: i.purchasePrice,
                       purchaseDate: i.purchaseDate, location: i.location, tags: i.tagsRaw, status: i.statusRaw,
                       rating: i.rating, isWishlist: i.isWishlist, forSale: i.forSale, valueMedian: i.valueMedian,
                       valueUpdatedAt: i.valueUpdatedAt, cover: covers ? i.coverData : nil,
                       manualOrder: i.manualOrder,
                       soldAt: i.soldAt, soldPrice: i.soldPrice, soldTo: i.soldTo, trashedAt: i.trashedAt,
                       sourceURL: i.sourceURL, wishPrice: i.wishPrice, language: i.language, tracklist: i.tracklist,
                       series: i.series, seriesNumber: i.seriesNumber, startedAt: i.startedAt, finishedAt: i.finishedAt, review: i.review,
                       isBorrowed: i.isBorrowed, borrowedFrom: i.borrowedFrom, borrowedAt: i.borrowedAt, borrowedDue: i.borrowedDue,
                       ebayListingID: i.ebayListingID, ebayStatus: i.ebayStatus, ebayViews: i.ebayViews, ebayWatchers: i.ebayWatchers,
                       ebayPrice: i.ebayPrice, ebayCheckedAt: i.ebayCheckedAt, priceOffers: i.priceOffersRaw.isEmpty ? nil : i.priceOffersRaw, priceOffersAt: i.priceOffersAt,
                       loans: i.loans.map { BackupLoan(uid: $0.uid, contactName: $0.contactName, contactID: $0.contactID,
                                                       lentAt: $0.lentAt, dueAt: $0.dueAt, returnedAt: $0.returnedAt) },
                       discogsListingID: i.discogsListingID,
                       saleFlaws: i.saleFlawsRaw.isEmpty ? nil : i.saleFlawsRaw, saleNote: i.saleNote.isEmpty ? nil : i.saleNote,
                       foundPrice: i.foundPrice, foundPriceAt: i.foundPriceAt,
                       valueLow: i.valueLow, valueHigh: i.valueHigh, valueCount: i.valueCount,
                       valueSource: i.valueSource.isEmpty ? nil : i.valueSource,
                       snapshots: i.snapshots.isEmpty ? nil : i.snapshots.map { BackupSnapshot(date: $0.date, median: $0.median) })
        }, credentials: creds)
        if complete {
            let ctx = items.first?.modelContext
            let shelves = ctx.flatMap { try? $0.fetch(FetchDescriptor<SmartShelf>(sortBy: [SortDescriptor(\.createdAt)])) } ?? []
            file.shelves = shelves.map { BackupShelf(uid: $0.uid, name: $0.name, symbol: $0.symbol, matchAll: $0.matchAll,
                                                     rulesJSON: $0.rulesJSON, createdAt: $0.createdAt) }
            file.settings = collectSettings()
        }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(file)
    }

    /// Spielt ein (entschlüsseltes) JSON-Backup ein: fehlende Artikel, Verkaufsmarkierungen, eigene Regale, Einstellungen, Zugänge.
    /// `existing` sind alle schon vorhandenen Artikel (auch im Papierkorb). Liefert die Meldung für den Nutzer.
    @MainActor
    static func restoreJSON(_ data: Data, existing: [Item], into context: ModelContext) throws -> String {
        let added = try importJSON(data, existing: existing, into: context)
        let marks = restoreSaleMarks(data, existing: existing)
        let extra = restoreExtras(data, into: context)
        var parts: [String] = [added == 0 ? String(localized: "Keine neuen Artikel gefunden.") : String(localized: "\(added) Artikel importiert.")]
        if marks > 0 { parts.append(String(localized: "\(marks) Verkaufsmarkierungen wiederhergestellt.")) }
        if !extra.isEmpty { parts.append(extra) }
        return parts.joined(separator: " ")
    }

    /// Stellt alles außer den Artikeln wieder her (eigene Regale, Einstellungen, Zugänge); liefert einen Satz für die Meldung oder "".
    @MainActor
    static func restoreExtras(_ data: Data, into context: ModelContext) -> String {
        let shelves = restoreShelves(data, into: context)
        let settings = restoreSettings(data)
        let creds = restoreCredentials(data)
        var parts: [String] = []
        if shelves > 0 { parts.append(String(localized: "\(shelves) eigene Regale")) }
        if settings > 0 { parts.append(String(localized: "\(settings) Einstellungen")) }
        if creds > 0 { parts.append(String(localized: "\(creds) Zugänge")) }
        return parts.isEmpty ? "" : String(localized: "Wiederhergestellt: \(parts.joined(separator: ", ")).")
    }

    /// Schreibt die im Backup enthaltenen Zugänge zurück in den Schlüsselbund; liefert die Anzahl.
    @discardableResult
    static func restoreCredentials(_ data: Data) -> Int {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let file = try? dec.decode(BackupFile.self, from: data), let creds = file.credentials else { return 0 }
        var n = 0
        for (k, v) in creds where credentialKeys.contains(k) && !v.isEmpty { Keychain.set(v, for: k); n += 1 }
        return n
    }

    /// Setzt „Zu verkaufen“ bei vorhandenen Artikeln wieder, die im Backup so markiert waren (verkaufte, gelöschte und bei eBay laufende bleiben unberührt).
    @MainActor
    static func restoreSaleMarks(_ data: Data, existing: [Item]) -> Int {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let file = try? dec.decode(BackupFile.self, from: data) else { return 0 }
        let marked = Set(file.items.filter(\.forSale).map(\.uid))
        var n = 0
        for i in existing where marked.contains(i.uid) && !i.forSale && !i.isSold && !i.isTrashed {
            i.forSale = true; n += 1
        }
        return n
    }

    /// Fügt nur Artikel hinzu, die es (per uid) noch nicht gibt.
    @MainActor
    static func importJSON(_ data: Data, existing: [Item], into context: ModelContext) throws -> Int {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let file = try dec.decode(BackupFile.self, from: data)
        let known = Set(existing.map(\.uid))
        var added = 0
        for b in file.items where !known.contains(b.uid) {
            let item = Item(title: b.title, kind: MediaKind(rawValue: b.kind) ?? .other)
            item.uid = b.uid; item.language = b.language ?? ""; item.tracklist = b.tracklist ?? ""; item.creator = b.creator; item.genre = b.genre; item.publisher = b.publisher
            item.barcode = b.barcode; item.discogsID = b.discogsID; item.year = b.year; item.pageCount = b.pageCount
            item.summary = b.summary; item.notes = b.notes; item.addedAt = b.addedAt; item.conditionRaw = b.condition
            item.purchasePrice = b.purchasePrice; item.purchaseDate = b.purchaseDate; item.location = b.location
            item.tagsRaw = b.tags; item.statusRaw = b.status; item.rating = b.rating; item.isWishlist = b.isWishlist
            item.forSale = b.forSale; item.valueMedian = b.valueMedian; item.valueUpdatedAt = b.valueUpdatedAt
            item.coverData = b.cover.map(CoverImage.optimized)
            if let m = b.manualOrder { item.manualOrder = m }
            item.soldAt = b.soldAt; item.soldPrice = b.soldPrice; item.soldTo = b.soldTo ?? ""; item.trashedAt = b.trashedAt
            item.sourceURL = b.sourceURL ?? ""; item.wishPrice = b.wishPrice
            item.series = b.series ?? ""; item.seriesNumber = b.seriesNumber
            item.startedAt = b.startedAt; item.finishedAt = b.finishedAt; item.review = b.review ?? ""
            item.isBorrowed = b.isBorrowed ?? false; item.borrowedFrom = b.borrowedFrom ?? ""
            item.borrowedAt = b.borrowedAt; item.borrowedDue = b.borrowedDue
            context.insert(item)
            item.ebayListingID = b.ebayListingID; item.ebayStatus = b.ebayStatus ?? ""; item.ebayViews = b.ebayViews
            item.ebayWatchers = b.ebayWatchers; item.ebayPrice = b.ebayPrice; item.ebayCheckedAt = b.ebayCheckedAt
            item.priceOffersRaw = b.priceOffers ?? ""; item.priceOffersAt = b.priceOffersAt
            item.discogsListingID = b.discogsListingID
            item.saleFlawsRaw = b.saleFlaws ?? ""; item.saleNote = b.saleNote ?? ""
            item.foundPrice = b.foundPrice; item.foundPriceAt = b.foundPriceAt
            item.valueLow = b.valueLow; item.valueHigh = b.valueHigh; item.valueCount = b.valueCount
            item.valueSource = b.valueSource ?? ""
            for s in b.snapshots ?? [] { context.insert(ValueSnapshot(item: item, date: s.date, median: s.median)) }
            for l in b.loans {
                let loan = Loan(item: item, contactName: l.contactName, contactID: l.contactID, lentAt: l.lentAt, dueAt: l.dueAt)
                loan.uid = l.uid; loan.returnedAt = l.returnedAt
                context.insert(loan)
            }
            added += 1
        }
        return added
    }
}

// MARK: Verschlüsselung

/// Verschlüsseltes Backup: eine JSON-Hülle (Endung bleibt .json) mit AES-256-GCM; der Schlüssel wird per PBKDF2 aus dem Kennwort abgeleitet.
enum BackupCrypto {
    static let iterations = 600_000

    private struct Envelope: Codable {
        var regalEncrypted: Int
        var kdf: String
        var iterations: Int
        var salt: Data
        var data: Data
    }

    enum Failure: LocalizedError {
        case wrongPassword, unreadable
        var errorDescription: String? {
            switch self {
            case .wrongPassword: String(localized: "Das Kennwort stimmt nicht.")
            case .unreadable: String(localized: "Das Backup konnte nicht entschlüsselt werden.")
            }
        }
    }

    static func isEncrypted(_ data: Data) -> Bool {
        (try? JSONDecoder().decode(Envelope.self, from: data))?.regalEncrypted == 1
    }

    private static func key(_ password: String, salt: Data, iterations: Int) -> SymmetricKey? {
        var derived = [UInt8](repeating: 0, count: 32)
        let saltBytes = [UInt8](salt)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
                                          saltBytes, saltBytes.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations),
                                          &derived, derived.count)
        return status == Int32(kCCSuccess) ? SymmetricKey(data: derived) : nil
    }

    static func encrypt(_ plain: Data, password: String) throws -> Data {
        var salt = Data(count: 16)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard ok == errSecSuccess, let k = key(password, salt: salt, iterations: iterations),
              let combined = try AES.GCM.seal(plain, using: k).combined else { throw Failure.unreadable }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(Envelope(regalEncrypted: 1, kdf: "PBKDF2-SHA256", iterations: iterations, salt: salt, data: combined))
    }

    static func decrypt(_ data: Data, password: String) throws -> Data {
        guard let env = try? JSONDecoder().decode(Envelope.self, from: data), env.regalEncrypted == 1,
              env.iterations > 0, env.iterations <= 5_000_000,
              let k = key(password, salt: env.salt, iterations: env.iterations),
              let box = try? AES.GCM.SealedBox(combined: env.data) else { throw Failure.unreadable }
        do { return try AES.GCM.open(box, using: k) } catch { throw Failure.wrongPassword }
    }
}

// MARK: CSV

enum CSV {
    static func escape(_ s: String) -> String {
        s.contains(where: { [",", "\"", "\n", "\r"].contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    static func export(_ items: [Item]) -> Data {
        let header = ["Title", "Creator", "Type", "Genre", "Publisher", "Barcode", "Year", "Pages", "Condition", "Location",
                      "Tags", "PurchasePrice", "PurchaseDate", "Value", "Wishlist", "ForSale", "LentTo", "Series", "SeriesNumber", "Rating", "Finished"]
        var lines = [header.joined(separator: ",")]
        for i in items {
            let row: [String] = [i.title, i.creator, i.kind.singular, i.genre, i.publisher, i.barcode,
                                 i.year.map(String.init) ?? "", i.pageCount.map(String.init) ?? "", i.condition.label, i.location,
                                 i.tagsRaw, i.purchasePrice.map { String($0) } ?? "",
                                 i.purchaseDate?.formatted(.iso8601.year().month().day()) ?? "",
                                 i.valueMedian.map { String(format: "%.2f", $0) } ?? "", i.isWishlist ? "yes" : "",
                                 i.forSale ? "yes" : "", i.activeLoan?.contactName ?? "",
                                 i.series, i.seriesNumber.map(NameSort.numberText) ?? "", i.rating > 0 ? String(i.rating) : "",
                                 i.finishedAt?.formatted(.iso8601.year().month().day()) ?? ""]
            lines.append(row.map(escape).joined(separator: ","))
        }
        return Data(("\u{FEFF}" + lines.joined(separator: "\n")).utf8)   // BOM: Excel erkennt UTF-8
    }

    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var inQuotes = false
        let chars = Array(text.replacingOccurrences(of: "\u{FEFF}", with: ""))
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else { field.append(c) }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n", "\r\n", "\r":
                    row.append(field); field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                default: field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    /// Erkennt Goodreads-, Discogs- und eigene Exporte anhand der Spaltennamen.
    @MainActor
    static func importItems(_ text: String, into context: ModelContext) -> Int {
        let rows = parse(text)
        guard let head = rows.first else { return 0 }
        let h = head.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        func val(_ names: [String], _ row: [String]) -> String {
            for n in names { if let i = h.firstIndex(of: n), i < row.count, !row[i].isEmpty { return row[i] } }
            return ""
        }
        func digits(_ s: String) -> String { s.filter { $0.isNumber || $0 == "X" } }
        let hasAuthor = h.contains("author"), hasArtist = h.contains("artist")
        var added = 0
        for row in rows.dropFirst() {
            let title = val(["title"], row)
            guard !title.isEmpty else { continue }
            let format = val(["format"], row).lowercased()
            let kind = MediaKind.from(label: val(["type"], row)) ??
                (hasAuthor ? .book : hasArtist ? (format.contains("vinyl") || format.contains("lp") ? .lp : .cd) : .other)
            let item = Item(title: title, kind: kind)
            item.creator = val(["creator", "author", "artist"], row)
            item.genre = val(["genre"], row)
            item.publisher = val(["publisher", "label"], row)
            item.barcode = digits(val(["barcode", "isbn13", "isbn", "ean"], row))
            item.year = Int(val(["year", "year published", "original publication year", "released"], row).prefix(4))
            item.pageCount = Int(val(["pages", "number of pages"], row))
            item.location = val(["location"], row)
            item.tagsRaw = val(["tags"], row)
            item.purchasePrice = Double(val(["purchaseprice"], row))
            item.isWishlist = val(["wishlist"], row) == "yes" || val(["exclusive shelf"], row) == "to-read"
            item.forSale = val(["forsale"], row) == "yes"
            if let r = Int(val(["my rating"], row)), (1...5).contains(r) { item.rating = r }
            if let r = Int(val(["rating"], row)), (1...5).contains(r), item.rating == 0 { item.rating = r }
            if val(["exclusive shelf"], row) == "read" { item.apply(status: .done) }
            item.series = val(["series"], row)
            item.seriesNumber = Double(val(["seriesnumber"], row).replacingOccurrences(of: ",", with: "."))
            if item.series.isEmpty, let found = SeriesInfo.parse(title: title) {   // Goodreads: „Titel (Reihe, #3)“
                item.series = found.series
                item.seriesNumber = found.number
            }
            if let c = Condition.allCases.first(where: { $0.label == val(["condition"], row) }) { item.condition = c }
            context.insert(item)
            added += 1
        }
        return added
    }
}

// MARK: Fehlende Cover und Daten ergänzen

@MainActor
enum Enrichment {
    /// Füllt nur leere Felder (Autor, Genre, Verlag, Beschreibung, Jahr, Seitenzahl, Discogs-Nummer) aus den Katalogen.
    /// Vorhandene Angaben bleiben unverändert, das Cover wird nicht angefasst. Liefert die Zahl der neu gefüllten Felder.
    @discardableResult
    static func fillFields(_ item: Item, lookup: LookupService = LookupService()) async -> Int {
        let missing = item.creator.isEmpty || item.genre.isEmpty || item.publisher.isEmpty
            || item.summary.isEmpty || item.year == nil || item.pageCount == nil
        guard missing else { return 0 }
        let text = "\(item.title) \(item.creator)".trimmingCharacters(in: .whitespaces)
        let q = item.barcode.isEmpty ? text : item.barcode
        guard !q.isEmpty, let draft = await lookup.search(q, kind: item.kind).first else { return 0 }
        var n = 0
        if item.creator.isEmpty, !draft.creator.isEmpty { item.creator = draft.creator; n += 1 }
        if item.genre.isEmpty, !draft.genre.isEmpty { item.genre = draft.genre; n += 1 }
        if item.publisher.isEmpty, !draft.publisher.isEmpty { item.publisher = draft.publisher; n += 1 }
        if item.summary.isEmpty, !draft.summary.isEmpty { item.summary = draft.summary; n += 1 }
        if item.year == nil, let y = draft.year { item.year = y; n += 1 }
        if item.pageCount == nil, let pc = draft.pageCount { item.pageCount = pc; n += 1 }
        if item.discogsID == nil, let d = draft.discogsID { item.discogsID = d; n += 1 }
        return n
    }

    /// Ergänzt fehlende Cover (aus allen Quellen) und leere Felder.
    static func run(_ items: [Item], progress: @escaping (Int, Int, String) -> Void) async -> Int {
        let lookup = LookupService()
        let finder = CoverFinder()
        let todo = items.filter { $0.coverData == nil }
        var filled = 0
        defer { progress(todo.count, todo.count, "") }
        for (n, item) in todo.enumerated() {
            progress(n, todo.count, [item.title, item.creator].filter { !$0.isEmpty }.joined(separator: " – "))
            let text = "\(item.title) \(item.creator)".trimmingCharacters(in: .whitespaces)
            let q = item.barcode.isEmpty ? text : item.barcode
            if let draft = await lookup.search(q, kind: item.kind).first {
                if let url = draft.coverURL { item.coverData = await lookup.coverData(from: url) }
                if item.title.hasPrefix("Unbekannt (") { item.title = draft.title }
                if item.creator.isEmpty { item.creator = draft.creator }
                if item.genre.isEmpty { item.genre = draft.genre }
                if item.publisher.isEmpty { item.publisher = draft.publisher }
                if item.summary.isEmpty { item.summary = draft.summary }
                if item.year == nil { item.year = draft.year }
                if item.pageCount == nil { item.pageCount = draft.pageCount }
                if item.barcode.isEmpty { item.barcode = draft.barcode }
                if item.discogsID == nil { item.discogsID = draft.discogsID }
            }
            if item.coverData == nil {
                item.coverData = await finder.best(barcode: item.barcode, query: text, kind: item.kind)
            }
            if item.coverData != nil { filled += 1 }
            try? await Task.sleep(for: .milliseconds(1100))   // API-Limits respektieren
        }
        return filled
    }
}
