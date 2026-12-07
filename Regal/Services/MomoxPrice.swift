import Foundation

/// Liest den Ankaufspreis von momox.de, so wie ihn die öffentliche Seite https://www.momox.de/offer/<ISBN> zeigt.
/// Es gibt keine offizielle Schnittstelle; die Seite kann sich ändern, dann liefert der Abruf einfach nichts.
enum MomoxPrice {
    struct Offer { let price: Double; let url: URL }

    enum Failure: LocalizedError {
        case unreachable(Int)
        case unreadable
        var errorDescription: String? {
            switch self {
            case .unreachable(let c): String(localized: "momox antwortet nicht (Status \(c)).")
            case .unreadable: String(localized: "momox-Seite nicht lesbar (Seitenaufbau geändert?).")
            }
        }
    }

    /// nil = momox kauft diesen Titel nicht an.
    static func offer(barcode: String) async throws -> Offer? {
        let code = barcode.filter { $0.isNumber || $0 == "X" || $0 == "x" }
        guard code.count == 10 || code.count == 13, let url = URL(string: "https://www.momox.de/offer/\(code)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("de-DE,de;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure.unreachable(status) }
        let html = String(decoding: data, as: UTF8.self)
        guard let price = parse(html) else {
            // Die Seite ist da, nennt aber keinen Preis: momox kauft den Titel nicht an – oder der Aufbau hat sich geändert.
            if html.contains("searchresult") || html.contains("Ankauf") { return nil }
            throw Failure.unreadable
        }
        return Offer(price: price, url: url)
    }

    /// Preis aus dem Block „searchresult-price-block“, sonst der erste Betrag in einem <span class="text-blackRedesign">.
    static func parse(_ html: String) -> Double? {
        let scope: Substring
        if let r = html.range(of: "searchresult-price-block") { scope = html[r.upperBound...] } else { scope = Substring(html) }
        let pattern = #"<span[^>]*class="[^"]*text-blackRedesign[^"]*"[^>]*>\s*([0-9]{1,4}(?:[.,][0-9]{2}))\s*(?:€|&euro;)"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: String(scope), range: NSRange(scope.startIndex..., in: scope)),
              let r = Range(m.range(at: 1), in: scope) else { return nil }
        return Double(scope[r].replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
    }
}
