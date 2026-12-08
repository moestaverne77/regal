import Foundation
import WebKit

/// Niedrigster Preis passender Angebote bei Kleinanzeigen. Keine offizielle Schnittstelle: Die Suche wird unsichtbar
/// geladen und die Trefferliste ausgelesen. Gesucht wird über den Titel, denn die ISBN/EAN steht dort meist nicht
/// in einem durchsuchten Feld. Es zählen nur Anzeigen, deren Titel alle Titelwörter enthält. Ein Richtwert, kein Ankauf.
enum KleinanzeigenPrice {
    static let name = "Kleinanzeigen"

    /// Zur Fehlersuche: was die Seite zuletzt zeigte, wenn kein Preis gefunden wurde (je Artikel).
    @MainActor static var diagnostics: [String: String] = [:]

    private static let script = """
    (function(){
      var arts = document.querySelectorAll('article[data-adid], article.aditem');
      var out = [];
      for (var i = 0; i < arts.length; i++) {
        var a = arts[i];
        var p = a.querySelector('[class*="price"]');
        var links = a.querySelectorAll('a[href*="/s-anzeige/"]');
        var l = links.length ? links[0] : null;
        var best = '';
        var cands = Array.prototype.slice.call(a.querySelectorAll('h2, h2 a, [class*="text-module-begin"]')).concat(Array.prototype.slice.call(links));
        for (var k = 0; k < cands.length; k++) { var s = (cands[k].innerText || '').trim(); if (s.length > best.length) best = s; }
        out.push({title: best, price: p ? p.innerText : '', href: l ? l.href : '', full: (a.innerText || '').slice(0, 500)});
      }
      return JSON.stringify({ads: out, text: document.body ? document.body.innerText.slice(0, 600) : ''});
    })()
    """

    /// Betrag aus „20 € VB“ oder „1.250,50 €“; nil bei „Zu verschenken“ oder ohne Preis.
    static func amount(_ text: String) -> Double? {
        guard let re = try? NSRegularExpression(pattern: #"(\d{1,3}(?:\.\d{3})*|\d+)(?:,(\d{1,2}))?\s*€"#),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let a = Range(m.range(at: 1), in: text) else { return nil }
        var s = text[a].replacingOccurrences(of: ".", with: "")
        if let b = Range(m.range(at: 2), in: text) { s += "." + text[b] }
        return Double(s)
    }

    @MainActor
    static func offer(for item: Item) async -> StoredOffer? {
        guard [.book, .cd, .lp, .dvd, .bluray, .game, .boardgame].contains(item.kind) else { return nil }
        let search = SellLinks.adSearch(item)
        let words = search.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count >= 2 }
        guard !words.isEmpty, !search.allSatisfy(\.isNumber) else { return nil }
        var comps = URLComponents(string: "https://www.kleinanzeigen.de/s-suchanfrage.html")!
        comps.queryItems = [URLQueryItem(name: "keywords", value: search)]
        guard let url = comps.url else { return nil }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 900), configuration: config)
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17 Safari/605.1.15"
        web.load(URLRequest(url: url, timeoutInterval: 20))
        defer { web.stopLoading() }

        diagnostics[item.uid] = nil
        var seen = String(localized: "Seite nicht geladen")
        var adCount = 0
        var sample = ""
        var best: [(price: Double, href: String, title: String)] = []
        var stable = 0, lastCount = -1
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(500))
            guard let json = try? await web.evaluateJavaScript(script) as? String,
                  let d = json.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let ads = o["ads"] as? [[String: String]] else { continue }
            seen = ((o["text"] as? String) ?? "").replacingOccurrences(of: "\n", with: " ").prefix(140).description
            guard !ads.isEmpty else { continue }
            adCount = ads.count
            if let f = ads.first { sample = "z. B. Titel „\((f["title"] ?? "").prefix(50))“, Preis „\((f["price"] ?? "").prefix(20))“, Text „\((f["full"] ?? "").replacingOccurrences(of: "\n", with: " | ").prefix(90))“" }
            best = ads.compactMap { ad in
                let full = ad["full"] ?? ""
                let hay = ((ad["title"] ?? "") + " " + full).lowercased()
                guard words.allSatisfy({ hay.contains($0) }),
                      let p = amount(ad["price"] ?? "") ?? amount(full), p >= 1 else { return nil }
                var t = (ad["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if t.filter(\.isLetter).count < 4 {
                    // Überschrift nicht erkannt (z. B. nur eine Bildzahl): längste Textzeile ohne Preis nehmen
                    t = full.split(separator: "\n").map(String.init)
                        .filter { !$0.contains("€") && $0.filter(\.isLetter).count >= 4 }
                        .max { $0.count < $1.count } ?? search
                }
                return (p, ad["href"] ?? "", t)
            }
            if ads.count == lastCount { stable += 1 } else { stable = 0; lastCount = ads.count }
            if stable >= 2 { break }
        }
        let sorted = best.sorted { $0.price < $1.price }
        guard let cheapest = sorted.first else {
            diagnostics[item.uid] = adCount == 0
                ? "„\(search)“: keine Anzeigenliste gelesen – \(seen)"
                : "„\(search)“: \(adCount) Anzeigen gelesen, keine passt mit Titel und Preis (\(sample))"
            return nil
        }
        let matches = sorted.prefix(40).map { StoredOffer.Match(title: $0.title, price: $0.price, url: $0.href) }
        return StoredOffer(name: name, price: cheapest.price, buyback: false,
                           url: cheapest.href.isEmpty ? url.absoluteString : cheapest.href,
                           matches: matches.count > 1 ? Array(matches) : nil)
    }
}
