import UIKit
import Vision

/// Ergebnis der Texterkennung auf dem Foto einer Karte.
struct CardOCR {
    struct Line { var text: String; var top: CGFloat; var height: CGFloat }
    var lines: [Line] = []
    /// Zweiter, genauerer Durchgang über den unteren Kartenrand (klein gedruckte Nummer und Set).
    var footer: [String] = []
    var number: String?
    /// Alle Angaben der Form „006/015“ (Nummer und Umfang des Sets).
    var fractions: [Fraction] = []
    struct Fraction: Hashable { var number: String; var total: String }
    var setCode: String?
    /// Mögliche Suchbegriffe für den Namen, wahrscheinlichste zuerst.
    var nameCandidates: [String] = []
    var texts: [String] { lines.map(\.text) }
}

/// Liest das ganze Foto einer Karte und leitet daraus Name, Sammlernummer, Set-Kürzel und mehrere Suchvarianten ab.
enum CardOCRReader {
    static func read(_ photo: UIImage) async -> CardOCR {
        await Task.detached(priority: .userInitiated) { readSync(photo) }.value
    }

    /// Die Nummer am unteren Rand ist nur gut einen Millimeter hoch und braucht viele Bildpunkte.
    private static let ocrSide: CGFloat = 3000

    private static func readSync(_ photo: UIImage) -> CardOCR {
        // 1) Karte ausschneiden und lesen, 2) bei wenig Text das ganze Foto, 3) bei noch weniger gedreht.
        var best = recognize(CardRanker.prepared(photo, cropToCard: true, maxSide: ocrSide))
        if best.count < 4 { let full = recognize(CardRanker.prepared(photo, cropToCard: false, maxSide: ocrSide)); if full.count > best.count { best = full } }
        if best.count < 3 {
            for turn in [UIImage.Orientation.right, .left] {
                guard let cg = photo.cgImage else { break }
                let rotated = UIImage(cgImage: cg, scale: 1, orientation: turn)
                let l = recognize(CardRanker.prepared(rotated, cropToCard: true, maxSide: ocrSide))
                if l.count > best.count { best = l }
            }
        }
        var ocr = CardOCR(lines: best)
        if let card = CardRanker.prepared(photo, cropToCard: true, maxSide: ocrSide),
           let bottom = card.cropping(to: CGRect(x: 0, y: card.height * 65 / 100, width: card.width, height: card.height * 35 / 100)) {
            ocr.footer = recognize(bottom, minimumTextHeight: 0).map(\.text)
        }
        ocr.fractions = fractions(in: best.map(\.text) + ocr.footer)
        ocr.number = ocr.fractions.first.map { "\($0.number)/\($0.total)" } ?? loneNumber(in: best)
        ocr.setCode = setCode(in: best.map(\.text))
        ocr.nameCandidates = nameCandidates(best)
        return ocr
    }

    private static func recognize(_ cg: CGImage?, minimumTextHeight: Float = 0.008) -> [CardOCR.Line] {
        guard let cg else { return [] }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        req.automaticallyDetectsLanguage = true
        req.minimumTextHeight = minimumTextHeight
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        return (req.results ?? []).compactMap { o in
            guard let c = o.topCandidates(1).first, !c.string.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let b = o.boundingBox   // Ursprung unten links, 0…1
            return CardOCR.Line(text: c.string, top: 1 - b.maxY, height: b.height)
        }
    }

    // MARK: Nummer und Set

    static func fractions(in texts: [String]) -> [CardOCR.Fraction] {
        guard let re = try? NSRegularExpression(pattern: #"([A-Z]{0,4}\d{1,3})\s*/\s*([A-Z]{0,4}\d{2,3})(?!\d)"#) else { return [] }
        var out: [CardOCR.Fraction] = []
        for s in texts {
            for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let a = Range(m.range(at: 1), in: s), let b = Range(m.range(at: 2), in: s) else { continue }
                var number = String(s[a])
                let total = String(s[b])
                // „E 004/015“: Der Buchstabe im Kästchen davor gehört nicht zur Nummer. Bei „TG27/TG30“ schon.
                if total.first?.isNumber == true { number = String(number.drop { !$0.isNumber }) }
                let f = CardOCR.Fraction(number: number, total: total)
                if !out.contains(f) { out.append(f) }
            }
        }
        return out
    }

    /// Einzeln stehende Nummer (neuere Magic-Karten), nur am unteren Rand. Weiter oben stehen Kraftpunkte und Schaden.
    private static func loneNumber(in lines: [CardOCR.Line]) -> String? {
        first(#"^\s*(\d{2,4})\s*[RUCMLST]?\s*$"#, in: lines.filter { $0.top > 0.75 }.map(\.text), group: 1)
    }

    private static func setCode(in texts: [String]) -> String? {
        first(#"\b([A-Z0-9]{3,5})\s*[•·\-]\s*(?:EN|DE|FR|IT|ES|PT|JA|KO|RU|ZH)\b"#, in: texts, group: 1)?.lowercased()
    }

    private static func first(_ pattern: String, in texts: [String], group: Int) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        for s in texts {
            if let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: group), in: s) { return String(s[r]) }
        }
        return nil
    }

    // MARK: Namen

    private static let noise: Set<String> = ["basic", "basis", "stage 1", "stage 2", "phase 1", "phase 2", "trainer", "item", "supporter",
                                             "ability", "illus.", "pokémon", "energy", "energie", "creature", "instant", "sorcery", "legendary", "stufe 1", "stufe 2", "unterstützer"]

    private static func isNoise(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("entwickelt sich") || t.hasPrefix("evolves from") { return true }
        // „PHASE2“ wird oft ohne Leerzeichen gelesen.
        let squeezed = t.replacingOccurrences(of: " ", with: "")
        return noise.contains { $0.replacingOccurrences(of: " ", with: "") == squeezed }
    }

    static func nameCandidates(_ lines: [CardOCR.Line]) -> [String] {
        func plausible(_ l: CardOCR.Line) -> Bool {
            let t = l.text.trimmingCharacters(in: .whitespaces)
            let letters = t.filter(\.isLetter).count
            return letters >= 3 && letters * 10 >= t.count * 6 && !t.contains("/") && !isNoise(t)
        }
        var out: [String] = []
        func add(_ s: String) {
            let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " .,:;-–—•·|_'\"`´"))
            guard t.count >= 3, !out.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
            out.append(t)
        }
        // Namen stehen im oberen Drittel: oberste, dann größte Zeilen zuerst.
        let top = lines.filter { $0.top < 0.35 && plausible($0) }
            .sorted { ($0.top - $0.height * 0.8) < ($1.top - $1.height * 0.8) }
        for l in top.prefix(4) { for v in variants(l.text) { add(v) } }
        // Notfalls die größten Zeilen aus dem Rest, jeweils mit ihrem längsten Wort.
        let rest = lines.filter { $0.top >= 0.35 && plausible($0) }.sorted { $0.height > $1.height }
        for l in rest.prefix(3) { add(l.text) }
        return Array(out.prefix(10))
    }

    /// Mehrere Schreibweisen derselben Zeile: bereinigt, ohne Zusatzwörter und ohne Kennzahlen, nur das längste Wort, dessen Anfang.
    static func variants(_ raw: String) -> [String] {
        var t = raw.trimmingCharacters(in: .whitespaces)
        t = t.replacingOccurrences(of: #"^(basic|basis|(stage|phase|stufe)\s*[12])\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"\s*\b(HP|KP|PV|PS)\s*\d{1,3}\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"\b\d{2,3}\s*(HP|KP|PV|PS)\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"^\d+\s+"#, with: "", options: .regularExpression)       // Manakosten/Zahlen vorn
        t = t.replacingOccurrences(of: #"\s+\d+$"#, with: "", options: .regularExpression)        // Zahlen hinten
        t = t.trimmingCharacters(in: .whitespaces)
        var v = [t]
        let words = t.split(separator: " ").map(String.init)
        let suffixes: Set<String> = ["ex", "gx", "v", "vmax", "vstar", "v-union", "break", "lv.x", "∗", "*"]
        if let last = words.last, suffixes.contains(last.lowercased()), words.count > 1 { v.append(words.dropLast().joined(separator: " ")) }
        if let longest = words.max(by: { $0.count < $1.count }), longest.count >= 4, longest != t {
            v.append(longest)
        }
        let base = (v.last ?? t)
        if base.count >= 7 { v.append(String(base.prefix(6))) }
        return v
    }
}

/// Sucht mit mehreren Varianten, bis Treffer da sind, und sortiert sie nach Ähnlichkeit mit dem Foto.
enum CardIdentifier {
    static func identify(_ ocr: CardOCR, photo: UIImage) async -> (results: [ItemDraft], query: String?) {
        var all: [ItemDraft] = []
        var seen = Set<String>()
        var used: String?
        var tried = Set<String>()
        // Lorcana zuerst: Die Fußzeile bestimmt die Karte eindeutig, der Name steht dort nicht oben wie bei anderen Spielen.
        let allText = ocr.texts + ocr.footer
        if Lorcana.looksLikeLorcana(allText) {
            var found = await Lorcana.shared.identify(allText)
            if found.count > 1 { found = await CardRanker.rank(photo: photo, drafts: found, number: ocr.number) }
            if let first = found.first { return (found, first.title) }
        }
        // Yu-Gi-Oh!, One Piece, Riftbound: Die aufgedruckte Kennung bestimmt die Karte.
        var coded = await CardGames.identify(allText)
        if !coded.isEmpty {
            if coded.count > 1 { coded = await CardRanker.rank(photo: photo, drafts: coded, number: ocr.number) }
            return (coded, coded[0].title)
        }
        // Pokémon: Nummer und Setumfang („006/015“) grenzen auf wenige Karten ein, der Name auf dem Foto entscheidet.
        var byNumber = await Catalogs.pokemonByNumber(ocr.fractions.map { ($0.number, $0.total) }, texts: allText)
        if !byNumber.isEmpty {
            if byNumber.count > 1 { byNumber = await CardRanker.rank(photo: photo, drafts: byNumber, number: ocr.number) }
            return (byNumber, byNumber[0].title)
        }
        func merge(_ found: [ItemDraft]) {
            for d in found where seen.insert("\(d.source)|\(d.title)|\(d.creator)").inserted { all.append(d) }
        }
        func hasNumberMatch() -> Bool {
            guard let n = ocr.number else { return false }
            let want = Catalogs.normNumber(n.split(separator: "/").first.map(String.init) ?? n)
            return all.contains { d in
                guard let r = d.creator.range(of: "#") else { return false }
                return Catalogs.normNumber(String(d.creator[r.upperBound...])) == want
            }
        }
        for q in ocr.nameCandidates {
            guard tried.insert(q.lowercased()).inserted else { continue }
            let found = await LookupService().search(q, kind: .card, cardNumber: ocr.number, cardSet: ocr.setCode)
            if found.isEmpty { continue }
            if used == nil { used = q }
            merge(found)
            if hasNumberMatch() || all.count >= 8 { break }
        }
        // Ohne Namenstreffer: Set und Nummer allein (Magic).
        if all.isEmpty, let set = ocr.setCode, ocr.number != nil {
            let found = await LookupService().search("set:\(set)", kind: .card, cardNumber: ocr.number, cardSet: nil)
            if !found.isEmpty { used = "set:\(set)"; merge(found) }
        }
        // Letzter Versuch: Lorcana-Karte, deren Fußzeile nicht lesbar war.
        if all.isEmpty {
            let found = await Lorcana.shared.identify(allText)
            if let first = found.first { used = first.title; merge(found) }
        }
        if all.count > 1 { all = await CardRanker.rank(photo: photo, drafts: all, number: ocr.number) }
        return (all, used)
    }
}
