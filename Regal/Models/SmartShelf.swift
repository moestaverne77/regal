import Foundation
import SwiftData

enum RuleField: String, Codable, CaseIterable, Identifiable {
    case kind, genre, creator, title, year, value, rating, condition, tag, location, lent, forSale
    var id: String { rawValue }
    var label: String {
        switch self {
        case .kind: String(localized: "Typ")
        case .genre: String(localized: "Genre")
        case .creator: String(localized: "Autor / Interpret")
        case .title: String(localized: "Titel")
        case .year: String(localized: "Jahr")
        case .value: String(localized: "Wert (€)")
        case .rating: String(localized: "Bewertung (Sterne)")
        case .condition: String(localized: "Zustand")
        case .tag: String(localized: "Tag")
        case .location: String(localized: "Standort")
        case .lent: String(localized: "Verliehen")
        case .forSale: String(localized: "Zu verkaufen")
        }
    }
    var ops: [RuleOp] {
        switch self {
        case .kind, .condition, .tag: [.equals, .notEquals]
        case .genre, .creator, .title, .location: [.contains, .equals, .notEquals]
        case .year, .value, .rating: [.greater, .less, .equals]
        case .lent, .forSale: [.equals]
        }
    }
    var defaultValue: String {
        switch self {
        case .kind: MediaKind.book.rawValue
        case .condition: Condition.sealed.rawValue
        case .lent, .forSale: "yes"
        default: ""
        }
    }
}

enum RuleOp: String, Codable, CaseIterable, Identifiable {
    case equals, notEquals, contains, greater, less
    var id: String { rawValue }
    var label: String {
        switch self {
        case .equals: String(localized: "ist")
        case .notEquals: String(localized: "ist nicht")
        case .contains: String(localized: "enthält")
        case .greater: String(localized: "größer als")
        case .less: String(localized: "kleiner als")
        }
    }
}

struct ShelfRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var field: RuleField = .genre
    var op: RuleOp = .contains
    var value = ""

    func matches(_ item: Item) -> Bool {
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        func compare(_ actual: Double) -> Bool {
            switch op {
            case .greater: actual > number(value)
            case .less: actual < number(value)
            default: actual == number(value)
            }
        }
        func text(_ actual: String) -> Bool {
            switch op {
            case .contains: actual.localizedCaseInsensitiveContains(value)
            case .notEquals: actual.caseInsensitiveCompare(value) != .orderedSame
            default: actual.caseInsensitiveCompare(value) == .orderedSame
            }
        }
        switch field {
        case .kind: return (item.kindRaw == value) == (op != .notEquals)
        case .condition: return (item.conditionRaw == value) == (op != .notEquals)
        case .tag:
            let has = item.tags.contains { $0.caseInsensitiveCompare(value) == .orderedSame }
            return has == (op != .notEquals)
        case .genre: return text(item.genre)
        case .creator: return text(item.creator)
        case .title: return text(item.title)
        case .location: return text(item.location)
        case .year: return compare(Double(item.year ?? 0))
        case .value: return compare(item.valueMedian ?? 0)
        case .rating: return compare(Double(item.rating))
        case .lent: return (item.activeLoan != nil) == (value == "yes")
        case .forSale: return item.forSale == (value == "yes")
        }
    }
}

/// Ein selbst definiertes Regal: Regeln füllen es automatisch.
@Model
final class SmartShelf {
    var uid: String = UUID().uuidString
    var name: String = ""
    var symbol: String = "sparkles.rectangle.stack"
    var matchAll: Bool = true
    var rulesJSON: String = "[]"
    var createdAt: Date = Date.now

    init(name: String) { self.name = name }

    var rules: [ShelfRule] {
        get { (try? JSONDecoder().decode([ShelfRule].self, from: Data(rulesJSON.utf8))) ?? [] }
        set { rulesJSON = (try? String(data: JSONEncoder().encode(newValue), encoding: .utf8)) ?? "[]" }
    }

    func matches(_ item: Item) -> Bool {
        guard item.isOwned else { return false }
        let rs = rules
        if rs.isEmpty { return true }
        return matchAll ? rs.allSatisfy { $0.matches(item) } : rs.contains { $0.matches(item) }
    }
}
