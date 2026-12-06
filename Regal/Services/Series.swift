import Foundation

/// Sortierung nach Nachname: „Moritz Hertel“ → „Hertel, Moritz“, „Thomas Mann“ → „Mann, Thomas“.
enum NameSort {
    private static let particles: Set<String> = ["von", "van", "vom", "zu", "zur", "zum", "de", "der", "den", "di", "da", "du",
                                                   "la", "le", "del", "della", "dos", "das", "bin", "ibn", "al", "el", "ten", "ter", "von der", "von dem"]
    private static let suffixes: Set<String> = ["jr.", "jr", "sr.", "sr", "ii", "iii", "iv"]
    private static let titles: Set<String> = ["dr.", "dr", "prof.", "prof", "sir", "dame", "mag.", "dipl.-ing."]

    static func stripArticle(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for article in ["the ", "der ", "die ", "das ", "los ", "les ", "ein ", "eine "] where name.lowercased().hasPrefix(article) {
            return String(name.dropFirst(article.count))
        }
        return name
    }

    /// Schlüssel zum Sortieren. Bei mehreren Autoren zählt der erste.
    static func key(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "" }
        for separator in [";", " & ", " und ", " and ", " / ", " u. ", " mit "] {
            if let r = name.range(of: separator) { name = String(name[..<r.lowerBound]) }
        }
        if let comma = name.firstIndex(of: ",") {
            let before = String(name[..<comma]).trimmingCharacters(in: .whitespaces)
            let after = String(name[name.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            // „Hertel, Moritz“ ist schon richtig herum; „Moritz Hertel, Anna Müller“ nicht.
            if !before.contains(" ") && !after.contains(",") && !after.isEmpty { return "\(before), \(after)" }
            name = before
        }
        var words = name.split(separator: " ").map(String.init)
        while let first = words.first, titles.contains(first.lowercased()), words.count > 1 { words.removeFirst() }
        while let last = words.last, suffixes.contains(last.lowercased()), words.count > 1 { words.removeLast() }
        guard words.count > 1, let last = words.last else { return words.first ?? name }
        var given = Array(words.dropLast())
        // Namensvorsätze („von“, „van“ …) gehören zum Nachnamen, sortiert wird aber nach dem Hauptteil.
        var prefix: [String] = []
        while let tail = given.last, particles.contains(tail.lowercased()) { prefix.insert(given.removeLast(), at: 0) }
        let rest = (given + prefix).joined(separator: " ")
        return rest.isEmpty ? last : "\(last), \(rest)"
    }

    static func numberText(_ n: Double) -> String {
        n == n.rounded() ? String(Int(n)) : String(format: "%g", n).replacingOccurrences(of: ".", with: ",")
    }
}

/// Reihen: Gruppieren, Band-Nummern erkennen, fehlende Bände finden.
enum SeriesInfo {
    struct Summary {
        var owned: [Int] = []
        var wished: [Int] = []
        var missing: [Int] = []
        var highest: Int = 0
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).localizedCaseInsensitiveCompare(b.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    static func inOrder(_ a: Item, _ b: Item) -> Bool {
        switch (a.series.isEmpty, b.series.isEmpty) {
        case (true, true): return a.title.localizedStandardCompare(b.title) == .orderedAscending
        case (true, false): return false
        case (false, true): return true
        default: break
        }
        let c = a.series.localizedStandardCompare(b.series)
        if c != .orderedSame { return c == .orderedAscending }
        switch (a.seriesNumber, b.seriesNumber) {
        case let (x?, y?) where x != y: return x < y
        case (nil, .some): return false
        case (.some, nil): return true
        default: return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// Alle vorkommenden Reihen (nur Besitz und Wunschliste), alphabetisch.
    static func names(in items: [Item]) -> [String] {
        var seen: [String: String] = [:]
        for i in items where !i.series.isEmpty && !i.isSold && !i.isBorrowed {
            let key = i.series.trimmingCharacters(in: .whitespaces).lowercased()
            if seen[key] == nil { seen[key] = i.series.trimmingCharacters(in: .whitespaces) }
        }
        return seen.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func summary(of series: String, in items: [Item]) -> Summary {
        var s = Summary()
        var owned = Set<Int>(), wished = Set<Int>()
        for i in items where same(i.series, series) && !i.isSold && !i.isBorrowed {
            guard let n = i.seriesNumber, n == n.rounded(), n >= 1, n <= 500 else { continue }
            if i.isWishlist { wished.insert(Int(n)) } else { owned.insert(Int(n)) }
        }
        s.owned = owned.sorted()
        s.wished = wished.subtracting(owned).sorted()
        s.highest = max(owned.max() ?? 0, wished.max() ?? 0)
        if s.highest > 0 {
            s.missing = (1...s.highest).filter { !owned.contains($0) && !wished.contains($0) }
        }
        return s
    }

    /// Kurzfassung für Zahlenfolgen: [1,2,3,5] → „1–3, 5“.
    static func ranges(_ numbers: [Int]) -> String {
        var parts: [String] = []
        var i = 0
        let n = numbers.sorted()
        while i < n.count {
            var j = i
            while j + 1 < n.count, n[j + 1] == n[j] + 1 { j += 1 }
            parts.append(j > i ? "\(n[i])–\(n[j])" : "\(n[i])")
            i = j + 1
        }
        return parts.joined(separator: ", ")
    }

    private static let patterns: [NSRegularExpression] = [
        // „Der Herr der Ringe, Band 2: Die zwei Türme“, „Asterix Nr. 5“, „Bd. 3“, „Vol. 4“, „#7“
        #"^(.+?)[\s,:–—-]+(?:Band|Bd\.?|Teil|Vol\.?|Volume|Book|Buch|Folge|Nr\.?|No\.?|#)\s*(\d{1,3})\b"#,
        // „Titel (Scheibenwelt #3)“, „Titel (Reihe, Band 3)“
        #"\(([^()]+?)[,\s]+(?:Band|Bd\.?|Teil|Vol\.?|Book|Buch|#)\s*(\d{1,3})\)"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// Versucht, Reihe und Bandnummer aus dem Titel abzulesen.
    static func parse(title: String) -> (series: String, number: Double)? {
        let range = NSRange(title.startIndex..., in: title)
        for regex in patterns {
            guard let m = regex.firstMatch(in: title, range: range), m.numberOfRanges >= 3,
                  let r1 = Range(m.range(at: 1), in: title), let r2 = Range(m.range(at: 2), in: title),
                  let n = Double(title[r2]) else { continue }
            let name = title[r1].trimmingCharacters(in: CharacterSet(charactersIn: " ,:–—-.#"))
            if name.count >= 2 { return (name, n) }
        }
        return nil
    }

    /// Trägt Reihe und Band für alle Artikel ein, bei denen das aus dem Titel hervorgeht. Gibt die Anzahl zurück.
    @discardableResult
    static func detect(in items: [Item], overwrite: Bool = false) -> Int {
        var n = 0
        for item in items where overwrite || item.series.isEmpty {
            guard let found = parse(title: item.title) else { continue }
            item.series = found.series
            item.seriesNumber = found.number
            n += 1
        }
        return n
    }
}
