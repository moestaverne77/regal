import Foundation
import SwiftData

enum MediaKind: String, Codable, CaseIterable, Identifiable {
    case book, lp, cd, dvd, bluray, game, boardgame, card, lego, comic, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .book: String(localized: "Bücher")
        case .lp: "LPs"
        case .cd: "CDs"
        case .dvd: "DVDs"
        case .bluray: String(localized: "Blu-rays")
        case .game: String(localized: "Spiele")
        case .boardgame: String(localized: "Brettspiele")
        case .card: String(localized: "Sammelkarten")
        case .lego: "LEGO"
        case .comic: String(localized: "Comics")
        case .other: String(localized: "Sonstiges")
        }
    }
    var singular: String {
        switch self {
        case .book: String(localized: "Buch")
        case .lp: "LP"
        case .cd: "CD"
        case .dvd: "DVD"
        case .bluray: String(localized: "Blu-ray")
        case .game: String(localized: "Spiel")
        case .boardgame: String(localized: "Brettspiel")
        case .card: String(localized: "Sammelkarte")
        case .lego: "LEGO"
        case .comic: String(localized: "Comic")
        case .other: String(localized: "Sonstiges")
        }
    }
    var symbol: String {
        switch self {
        case .book: "book.closed"
        case .lp: "record.circle"
        case .cd: "opticaldisc"
        case .dvd: "film"
        case .bluray: "film.stack"
        case .game: "gamecontroller"
        case .boardgame: "dice"
        case .card: "rectangle.stack"
        case .lego: "puzzlepiece"
        case .comic: "text.bubble"
        case .other: "shippingbox"
        }
    }
    /// Breite / Höhe des Covers
    var coverAspect: CGFloat {
        switch self {
        case .book: 0.66
        case .lp, .cd, .other: 1
        case .dvd, .bluray: 0.72
        case .game: 0.8
        case .boardgame: 1
        case .card: 0.72
        case .lego: 1.25
        case .comic: 0.66
        }
    }
    static func from(label: String) -> MediaKind? {
        let l = label.lowercased()
        return allCases.first { $0.singular.lowercased() == l || $0.title.lowercased() == l || $0.rawValue == l }
    }
}

enum Condition: String, CaseIterable, Identifiable {
    case unknown, sealed, mint, veryGood, good, fair, worn
    var id: String { rawValue }
    var label: String {
        switch self {
        case .unknown: String(localized: "Nicht angegeben")
        case .sealed: String(localized: "Neu / eingeschweißt")
        case .mint: String(localized: "Neuwertig (M / NM)")
        case .veryGood: String(localized: "Sehr gut (VG+)")
        case .good: String(localized: "Gut (VG)")
        case .fair: String(localized: "Akzeptabel (G)")
        case .worn: String(localized: "Abgenutzt")
        }
    }
}

enum ReadStatus: String, CaseIterable, Identifiable {
    case none, backlog, inProgress, done
    var id: String { rawValue }
    func label(for kind: MediaKind) -> String {
        let verb: (String, String, String)
        switch kind {
        case .book: verb = (String(localized: "Ungelesen"), String(localized: "Lese ich gerade"), String(localized: "Gelesen"))
        case .lp, .cd: verb = (String(localized: "Ungehört"), String(localized: "Höre ich gerade"), String(localized: "Gehört"))
        case .dvd, .bluray: verb = (String(localized: "Ungesehen"), String(localized: "Sehe ich gerade"), String(localized: "Gesehen"))
        case .game: verb = (String(localized: "Ungespielt"), String(localized: "Spiele ich gerade"), String(localized: "Durchgespielt"))
        case .boardgame: verb = (String(localized: "Ungespielt"), String(localized: "Spiele ich gerade"), String(localized: "Gespielt"))
        case .card: verb = (String(localized: "Offen"), String(localized: "In Benutzung"), String(localized: "Erledigt"))
        case .lego: verb = (String(localized: "Ungebaut"), String(localized: "Baue ich gerade"), String(localized: "Gebaut"))
        case .comic: verb = (String(localized: "Ungelesen"), String(localized: "Lese ich gerade"), String(localized: "Gelesen"))
        case .other: verb = (String(localized: "Offen"), String(localized: "In Benutzung"), String(localized: "Erledigt"))
        }
        switch self {
        case .none: return "–"
        case .backlog: return verb.0
        case .inProgress: return verb.1
        case .done: return verb.2
        }
    }
}

@Model
final class Item {
    var uid: String = UUID().uuidString
    var title: String = ""
    var kindRaw: String = MediaKind.other.rawValue
    var creator: String = ""        // Autor / Interpret / Regie
    var genre: String = ""
    var publisher: String = ""
    var language: String = ""      // ISO-639-1-Code, z. B. „de“
    var tracklist: String = ""     // LP/CD: eine Zeile je Titel (Position⇥Titel⇥Dauer)
    var barcode: String = ""
    var discogsID: Int?
    var year: Int?
    var pageCount: Int?
    var summary: String = ""
    var notes: String = ""
    var addedAt: Date = Date.now
    /// Eigene Reihenfolge (Sortierung „Eigene Reihenfolge“). Kleinere Werte stehen weiter vorn.
    var manualOrder: Double = 0
    /// Discogs-Inserat, falls aus Regal eingestellt.
    var discogsListingID: Int?
    // Verkauf
    var saleFlawsRaw: String = ""      // angekreuzte Mängel, mit | getrennt
    var saleNote: String = ""
    var soldAt: Date?
    /// Gesetzt, wenn das Objekt im Papierkorb liegt.
    var trashedAt: Date?
    var soldPrice: Double?
    var soldTo: String = ""
    // Wunschliste
    var sourceURL: String = ""         // Fundstelle (Link)
    var wishPrice: Double?             // Zielpreis
    var foundPrice: Double?            // zuletzt gesehener Preis auf der Fundstelle
    var foundPriceAt: Date?
    var ebayListingID: String?
    /// Zuletzt am Mac abgefragter eBay-Stand; die iOS-App zeigt ihn über iCloud an.
    var ebayStatus: String = ""
    var ebayViews: Int?
    var ebayWatchers: Int?
    var ebayPrice: Double?
    var ebayCheckedAt: Date?
    /// Zuletzt abgerufene Ankaufs- und Marktplatzpreise (momox, rebuy, medimops …) als JSON, samt Abrufzeit.
    var priceOffersRaw: String = ""
    var priceOffersAt: Date?
    // Reihe / Serie
    var series: String = ""
    var seriesNumber: Double?
    // Lesen / Nutzung
    var startedAt: Date?
    var finishedAt: Date?
    var review: String = ""
    @Attribute(.externalStorage) var coverData: Data?

    // Besitz
    var conditionRaw: String = Condition.unknown.rawValue
    var purchasePrice: Double?
    var purchaseDate: Date?
    var location: String = ""
    var tagsRaw: String = ""
    var statusRaw: String = ReadStatus.none.rawValue
    var rating: Int = 0
    var isWishlist: Bool = false
    var forSale: Bool = false
    // Ausgeliehen von anderen
    var isBorrowed: Bool = false
    var borrowedFrom: String = ""
    var borrowedAt: Date?
    var borrowedDue: Date?

    // Wert
    var valueLow: Double?
    var valueMedian: Double?
    var valueHigh: Double?
    var valueCount: Int?
    var valueSource: String = ""
    var valueUpdatedAt: Date?

    // CloudKit verlangt optionale Beziehungen.
    @Relationship(deleteRule: .cascade, inverse: \Loan.item) var loanList: [Loan]? = []
    @Relationship(deleteRule: .cascade, inverse: \ValueSnapshot.item) var snapshotList: [ValueSnapshot]? = []

    init(title: String, kind: MediaKind) {
        self.title = title
        self.kindRaw = kind.rawValue
        self.manualOrder = -Date.now.timeIntervalSinceReferenceDate   // neue Artikel stehen vorn
    }

    var kind: MediaKind {
        get { MediaKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }
    var condition: Condition {
        get { Condition(rawValue: conditionRaw) ?? .unknown }
        set { conditionRaw = newValue.rawValue }
    }
    var status: ReadStatus {
        get { ReadStatus(rawValue: statusRaw) ?? .none }
        set { statusRaw = newValue.rawValue }
    }
    var tags: [String] {
        tagsRaw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// Gehört mir: weder Wunschliste noch von jemandem ausgeliehen.
    var isSold: Bool { soldAt != nil }
    var priceOffers: [StoredOffer] {
        get { (try? JSONDecoder().decode([StoredOffer].self, from: Data(priceOffersRaw.utf8))) ?? [] }
        set { priceOffersRaw = (try? String(decoding: JSONEncoder().encode(newValue), as: UTF8.self)) ?? ""; priceOffersAt = .now }
    }
    /// Höchster Sofort-Ankaufspreis aus den zuletzt abgerufenen Preisen.
    var bestBuyback: StoredOffer? { priceOffers.filter(\.buyback).max { $0.price < $1.price } }
    /// Trägt den Artikel als an diesen Ankäufer verkauft ein (Preis = Festpreis).
    func sell(to offer: StoredOffer) {
        soldAt = .now; soldPrice = offer.price; soldTo = offer.name; forSale = false
    }
    var isTrashed: Bool { trashedAt != nil }
    func moveToTrash() { trashedAt = .now }
    func restoreFromTrash() { trashedAt = nil }
    var isOwned: Bool { !isWishlist && !isBorrowed && soldAt == nil }
    var loans: [Loan] { loanList ?? [] }
    var snapshots: [ValueSnapshot] { snapshotList ?? [] }
    var activeLoan: Loan? { loans.first { $0.returnedAt == nil } }
    var pastLoans: [Loan] { loans.filter { $0.returnedAt != nil }.sorted { $0.lentAt > $1.lentAt } }
    var primaryGenre: String {
        genre.components(separatedBy: "/").first?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// Setzt den Status und trägt Beginn und Ende automatisch ein.
    func apply(status new: ReadStatus) {
        status = new
        switch new {
        case .none, .backlog:
            startedAt = nil
            finishedAt = nil
        case .inProgress:
            if startedAt == nil { startedAt = .now }
            finishedAt = nil
        case .done:
            if finishedAt == nil { finishedAt = .now }
        }
    }

    /// Sortierschlüssel für „Autor / Interpret“: bei Büchern und Filmen nach Nachname.
    var creatorSortKey: String {
        switch kind {
        case .book, .dvd, .bluray: NameSort.key(creator)
        default: NameSort.stripArticle(creator)
        }
    }
    var seriesLabel: String {
        guard !series.isEmpty else { return "" }
        return seriesNumber.map { "\(series) \(NameSort.numberText($0))" } ?? series
    }

    func matches(_ query: String) -> Bool {
        if ([title, creator, genre, barcode, publisher, location, tagsRaw, series]).contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return true }
        // LPs und CDs: auch die Titel der Titelliste durchsuchen (ab drei Zeichen, damit „1“ nicht alles findet).
        guard query.count >= 3, !tracklist.isEmpty else { return false }
        return tracklist.split(separator: "\n").contains { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            return (f.count > 1 ? f[1] : f[0]).localizedCaseInsensitiveContains(query)
        }
    }

    /// Entwurf für einen Verkaufstext (eBay, Kleinanzeigen …).
    var saleText: String {
        var lines = ["\(kind.singular): \(title)"]
        if !creator.isEmpty { lines.append(creator) }
        let meta = [publisher, year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        if !meta.isEmpty { lines.append(meta) }
        if condition != .unknown { lines.append(String(localized: "Zustand: \(condition.label)")) }
        if !barcode.isEmpty { lines.append(String(localized: "EAN/ISBN: \(barcode)")) }
        if !summary.isEmpty { lines.append("\n" + String(summary.prefix(400))) }
        if let m = valueMedian { lines.append(String(localized: "\nPreisvorschlag: ca. \(m.formatted(.currency(code: "EUR")))")) }
        lines.append(String(localized: "\nPrivatverkauf, keine Garantie und keine Rücknahme. Versand möglich."))
        return lines.joined(separator: "\n")
    }

    /// Einheitliche Schreibweise der Nummer: gültige ISBN-10 wird zur ISBN-13 (978 …), Bindestriche und Leerzeichen
    /// fallen weg. Alles andere (EAN, UPC, unklare Eingaben) bleibt unverändert.
    static func normalizedBarcode(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = trimmed.filter { $0.isNumber || $0 == "X" || $0 == "x" }.uppercased()
        if c.count == 13, c.allSatisfy(\.isNumber) { return c }
        guard c.count == 10, c.dropLast().allSatisfy(\.isNumber) else { return trimmed }
        let vals = c.map { $0 == "X" ? 10 : ($0.wholeNumberValue ?? -1) }
        guard !vals.contains(-1), vals.enumerated().reduce(0, { $0 + $1.element * (10 - $1.offset) }) % 11 == 0 else { return trimmed }
        let body = "978" + c.prefix(9)
        let sum = body.compactMap(\.wholeNumberValue).enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
        return body + String((10 - sum % 10) % 10)
    }

    /// Bringt alle gespeicherten Nummern in die einheitliche Schreibweise (läuft beim Start, vor dem Duplikat-Abgleich).
    @MainActor static func normalizeBarcodes(in context: ModelContext) {
        guard let all = try? context.fetch(FetchDescriptor<Item>()) else { return }
        var changed = false
        for i in all {
            let n = normalizedBarcode(i.barcode)
            if n != i.barcode { i.barcode = n; changed = true }
        }
        if changed { try? context.save() }
    }

    static func make(from draft: ItemDraft, kind: MediaKind, cover: Data?) -> Item {
        let item = Item(title: draft.title, kind: kind)
        item.creator = draft.creator
        item.genre = draft.genre
        item.publisher = draft.publisher
        item.language = draft.language
        item.barcode = normalizedBarcode(draft.barcode)
        item.discogsID = draft.discogsID
        item.year = draft.year
        item.pageCount = draft.pageCount
        item.summary = draft.summary
        item.coverData = cover
        return item
    }
}

@Model
final class Loan {
    var uid: String = UUID().uuidString
    var item: Item?
    var contactName: String = ""
    var contactID: String?
    var lentAt: Date = Date.now
    var dueAt: Date?
    var returnedAt: Date?

    init(item: Item, contactName: String, contactID: String?, lentAt: Date, dueAt: Date?) {
        self.item = item
        self.contactName = contactName
        self.contactID = contactID
        self.lentAt = lentAt
        self.dueAt = dueAt
    }

    var isOverdue: Bool {
        guard returnedAt == nil, let dueAt else { return false }
        return dueAt < .now
    }

    func markReturned() {
        returnedAt = .now
        Reminders.cancel(self)
    }

    var reminderText: String {
        String(localized: "Hallo \(contactName), ich wollte dich an „\(item?.title ?? "")“ erinnern, das ich dir am \(lentAt.formatted(date: .long, time: .omitted)) geliehen habe. Magst du es mir bald zurückgeben? Danke!")
    }
}

/// Ein Preispunkt pro Tag und Artikel, Grundlage für die Wertentwicklung.
@Model
final class ValueSnapshot {
    var item: Item?
    var date: Date = Date.now
    var median: Double = 0
    init(item: Item, date: Date, median: Double) {
        self.item = item
        self.date = date
        self.median = median
    }
}

enum SortKey: String, CaseIterable, Identifiable {
    case addedAt, title, creator, series, year, value, manual
    var id: String { rawValue }
    var label: String {
        switch self {
        case .addedAt: String(localized: "Zuletzt hinzugefügt")
        case .title: String(localized: "Titel")
        case .creator: String(localized: "Autor / Interpret (Nachname)")
        case .series: String(localized: "Reihe und Band")
        case .year: String(localized: "Jahr")
        case .value: String(localized: "Wert")
        case .manual: String(localized: "Eigene Reihenfolge")
        }
    }
    func areInIncreasingOrder(_ a: Item, _ b: Item) -> Bool {
        switch self {
        case .addedAt: a.addedAt > b.addedAt
        case .title: a.title.localizedStandardCompare(b.title) == .orderedAscending
        case .creator:
            a.creatorSortKey.localizedStandardCompare(b.creatorSortKey) == .orderedSame
                ? a.title.localizedStandardCompare(b.title) == .orderedAscending
                : a.creatorSortKey.localizedStandardCompare(b.creatorSortKey) == .orderedAscending
        case .series: SeriesInfo.inOrder(a, b)
        case .year: (a.year ?? 0) > (b.year ?? 0)
        case .value: (a.valueMedian ?? 0) > (b.valueMedian ?? 0)
        case .manual: a.manualOrder != b.manualOrder ? a.manualOrder < b.manualOrder : a.addedAt > b.addedAt
        }
    }
}

enum ShelfLayout: String, CaseIterable, Identifiable {
    case shelf, shelf3D, spines, table
    var id: String { rawValue }
}

/// Ein abgerufener Preis eines Ankaufs- oder Verkaufsdienstes.
struct StoredOffer: Codable, Hashable {
    var name: String
    var price: Double
    var buyback: Bool
    var url: String
    /// Alle gefundenen Einzelangebote (z. B. bei Kleinanzeigen), günstigstes zuerst.
    var matches: [Match]? = nil

    struct Match: Codable, Hashable, Identifiable {
        var title: String
        var price: Double
        var url: String
        var id: String { url.isEmpty ? title : url }
    }
}
