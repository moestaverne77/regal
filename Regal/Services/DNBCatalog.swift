import Foundation

/// Katalog der Deutschen Nationalbibliothek über die SRU-Schnittstelle (kostenlos, ohne Anmeldung, Daten unter CC0).
/// Liefert vor allem bei deutschen Büchern Verlag, Jahr und Seitenzahl.
enum DNBCatalog {
    static let name = "Deutsche Nationalbibliothek"

    /// Datensatz zur ISBN/EAN, oder nil.
    static func draft(code: String) async -> ItemDraft? {
        let digits = code.filter { $0.isNumber || $0 == "X" || $0 == "x" }
        guard digits.count >= 10,
              let url = URL(string: "https://services.dnb.de/sru/dnb?version=1.1&operation=searchRetrieve&query=num%3D\(digits)&recordSchema=MARC21-xml&maximumRecords=1")
        else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("application/xml", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await LookupService.session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data, code: digits)
    }

    // MARK: MARC 21 (XML)

    private struct Field { var tag: String; var ind2: String; var subs: [(code: String, value: String)] }

    private final class Parser: NSObject, XMLParserDelegate {
        var fields: [Field] = []
        private var current: Field?
        private var code: String?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            switch name.split(separator: ":").last.map(String.init) ?? name {
            case "datafield": current = Field(tag: a["tag"] ?? "", ind2: a["ind2"] ?? " ", subs: [])
            case "subfield": code = a["code"]; text = ""
            default: break
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if code != nil { text += string } }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name.split(separator: ":").last.map(String.init) ?? name {
            case "subfield": if let c = code { current?.subs.append((c, text)) }; code = nil
            case "datafield": if let f = current { fields.append(f) }; current = nil
            default: break
            }
        }
    }

    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\u{0098}", with: "").replacingOccurrences(of: "\u{009C}", with: "")
            .replacingOccurrences(of: "¬", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while let l = t.last, " /:;,.=".contains(l), t.count > 1 { t.removeLast() }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// „Nachname, Vorname“ → „Vorname Nachname“
    private static func person(_ s: String) -> String {
        let t = clean(s)
        guard let r = t.range(of: ", ") else { return t }
        return String(t[r.upperBound...]) + " " + String(t[..<r.lowerBound])
    }

    static func parse(_ data: Data, code: String) -> ItemDraft? {
        let p = Parser()
        let xml = XMLParser(data: data)
        xml.delegate = p
        guard xml.parse() || !p.fields.isEmpty else { return nil }
        func subs(_ tag: String, _ c: String, ind2: String? = nil) -> [String] {
            p.fields.filter { $0.tag == tag && (ind2 == nil || $0.ind2 == ind2) }
                .compactMap { $0.subs.first { $0.code == c }?.value }
        }
        guard let main = subs("245", "a").first.map(clean), !main.isEmpty else { return nil }
        let sub = subs("245", "b").first.map(clean) ?? ""
        var d = ItemDraft(title: sub.isEmpty ? main : "\(main) – \(sub)", kind: .book)

        var authors = subs("100", "a").map(person)
        for f in p.fields where f.tag == "700" && f.subs.contains(where: { $0.code == "4" && $0.value == "aut" }) {
            if let n = f.subs.first(where: { $0.code == "a" })?.value { authors.append(person(n)) }
        }
        d.creator = Array(NSOrderedSet(array: authors.filter { !$0.isEmpty }).array as? [String] ?? authors).prefix(3).joined(separator: ", ")

        let pubFields = p.fields.filter { ($0.tag == "264" && $0.ind2 == "1") || $0.tag == "260" }
        d.publisher = pubFields.compactMap { $0.subs.first { $0.code == "b" }?.value }.first.map(clean) ?? ""
        if let c = pubFields.compactMap({ $0.subs.first { $0.code == "c" }?.value }).first,
           let r = c.range(of: #"\d{4}"#, options: .regularExpression) { d.year = Int(c[r]) }
        if let a = subs("300", "a").first, let r = a.range(of: #"\d+"#, options: .regularExpression) { d.pageCount = Int(a[r]) }
        d.summary = subs("520", "a").first.map(clean) ?? ""
        d.language = Languages.normalize(subs("041", "a").first ?? "")
        let isbn = subs("020", "a").first { $0.filter(\.isNumber).count == 13 }?.filter(\.isNumber)
        d.barcode = isbn ?? code
        d.source = name
        return d
    }
}
