import Foundation
import SwiftData

enum MediaKind: String, Codable, CaseIterable, Identifiable {
    case book, lp, cd, dvd, bluray, game, boardgame, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .book: "Bücher"
        case .lp: "LPs"
        case .cd: "CDs"
        case .dvd: "DVDs"
        case .bluray: "Blu-rays"
        case .game: "Spiele"
        case .boardgame: "Brettspiele"
        case .other: "Sonstiges"
        }
    }
    var singular: String {
        switch self {
        case .book: "Buch"
        case .lp: "LP"
        case .cd: "CD"
        case .dvd: "DVD"
        case .bluray: "Blu-ray"
        case .game: "Spiel"
        case .boardgame: "Brettspiel"
        case .other: "Sonstiges"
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
        case .unknown: "Nicht angegeben"
        case .sealed: "Neu / eingeschweißt"
        case .mint: "Neuwertig (M / NM)"
        case .veryGood: "Sehr gut (VG+)"
        case .good: "Gut (VG)"
        case .fair: "Akzeptabel (G)"
        case .worn: "Abgenutzt"
        }
    }
}

enum ReadStatus: String, CaseIterable, Identifiable {
    case none, backlog, inProgress, done
    var id: String { rawValue }
    func label(for kind: MediaKind) -> String {
        let verb: (String, String, String)
        switch kind {
        case .book: verb = ("Ungelesen", "Lese ich gerade", "Gelesen")
        case .lp, .cd: verb = ("Ungehört", "Höre ich gerade", "Gehört")
        case .dvd, .bluray: verb = ("Ungesehen", "Sehe ich gerade", "Gesehen")
        case .game: verb = ("Ungespielt", "Spiele ich gerade", "Durchgespielt")
        case .boardgame: verb = ("Ungespielt", "Spiele ich gerade", "Gespielt")
        case .other: verb = ("Offen", "In Benutzung", "Erledigt")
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
    var soldPrice: Double?
    var soldTo: String = ""
    // Wunschliste
    var sourceURL: String = ""         // Fundstelle (Link)
    var wishPrice: Double?             // Zielpreis
    var foundPrice: Double?            // zuletzt gesehener Preis auf der Fundstelle
    var foundPriceAt: Date?
    var ebayListingID: String?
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
        ([title, creator, genre, barcode, publisher, location, tagsRaw, series]).contains { $0.localizedCaseInsensitiveContains(query) }
    }

    /// Entwurf für einen Verkaufstext (eBay, Kleinanzeigen …).
    var saleText: String {
        var lines = ["\(kind.singular): \(title)"]
        if !creator.isEmpty { lines.append(creator) }
        let meta = [publisher, year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        if !meta.isEmpty { lines.append(meta) }
        if condition != .unknown { lines.append("Zustand: \(condition.label)") }
        if !barcode.isEmpty { lines.append("EAN/ISBN: \(barcode)") }
        if !summary.isEmpty { lines.append("\n" + String(summary.prefix(400))) }
        if let m = valueMedian { lines.append("\nPreisvorschlag: ca. \(m.formatted(.currency(code: "EUR")))") }
        lines.append("\nPrivatverkauf, keine Garantie und keine Rücknahme. Versand möglich.")
        return lines.joined(separator: "\n")
    }

    static func make(from draft: ItemDraft, kind: MediaKind, cover: Data?) -> Item {
        let item = Item(title: draft.title, kind: kind)
        item.creator = draft.creator
        item.genre = draft.genre
        item.publisher = draft.publisher
        item.barcode = draft.barcode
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
        "Hallo \(contactName), ich wollte dich an „\(item?.title ?? "")“ erinnern, das ich dir am \(lentAt.formatted(date: .long, time: .omitted)) geliehen habe. Magst du es mir bald zurückgeben? Danke!"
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
        case .addedAt: "Zuletzt hinzugefügt"
        case .title: "Titel"
        case .creator: "Autor / Interpret (Nachname)"
        case .series: "Reihe und Band"
        case .year: "Jahr"
        case .value: "Wert"
        case .manual: "Eigene Reihenfolge"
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
