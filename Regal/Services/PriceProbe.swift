import Foundation
import WebKit

/// Liest Preise von Verkaufs- und Ankaufsseiten, indem die Suche unsichtbar in einer Web-Ansicht geladen und der sichtbare Text ausgewertet wird.
/// Es sind keine offiziellen Schnittstellen. Die Werte sind Richtwerte; „Öffnen“ zeigt immer die Seite selbst.
enum PriceProbe {
    enum Service: String, CaseIterable {
        case rebuy, medimops, booklooker, zvab

        var name: String {
            switch self {
            case .rebuy: "rebuy"
            case .medimops: "medimops"
            case .booklooker: "Booklooker"
            case .zvab: "ZVAB"
            }
        }
        /// Ankauf = fester Preis, den der Dienst zahlt; sonst ein Marktplatz (niedrigster Angebotspreis).
        var isBuyback: Bool { self == .rebuy }

        func url(code: String) -> URL? {
            switch self {
            case .rebuy: URL(string: "https://www.rebuy.de/verkaufen/suche?query=\(code)")
            case .medimops: URL(string: "https://www.medimops.de/produkte-C0/?fcIsSearch=1&searchparam=\(code)")
            case .booklooker: URL(string: "https://www.booklooker.de/B%C3%BCcher/Angebote/isbn=\(code)")
            case .zvab: URL(string: "https://www.zvab.com/servlet/SearchResults?isbn=\(code)")
            }
        }

        func applies(to kind: MediaKind) -> Bool {
            switch self {
            case .rebuy, .medimops: [.book, .cd, .lp, .dvd, .bluray, .game].contains(kind)
            case .booklooker, .zvab: kind == .book
            }
        }
    }

    /// Letzter Seitenzustand je Dienst, wenn kein Preis gefunden wurde (zur Fehlersuche).
    @MainActor static var diagnostics: [Service: String] = [:]

    /// 10-stellige ISBN → 13-stellig (978 …), damit alle Dienste den Titel finden; andere Codes bleiben unverändert.
    static func isbn13(_ raw: String) -> String {
        let code = raw.filter { $0.isNumber || $0 == "X" || $0 == "x" }
        guard code.count == 10 else { return code }
        let body = "978" + code.prefix(9)
        let digits = body.compactMap(\.wholeNumberValue)
        guard digits.count == 12 else { return code }
        let sum = digits.enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
        return body + String((10 - sum % 10) % 10)
    }

    struct Result { let service: Service; let price: Double; let count: Int; let url: URL }

    /// Liefert Seitentext, aktuelle Adresse und – falls es eine Trefferliste ist – den ersten Link auf eine Produktseite (…_12345).
    private static let script = """
    (function(){
      var link = null;
      var as = document.querySelectorAll('a[href]');
      for (var i = 0; i < as.length; i++) {
        var h = as[i].getAttribute('href') || '';
        if (/\\/verkaufen\\/[^\\/?#]+\\/[^\\/?#]+_\\d+/.test(h)) { link = as[i].href; break; }
      }
      return JSON.stringify({text: document.body ? document.body.innerText.slice(0, 20000) : '', href: location.href, link: link,
        medimops: Array.prototype.map.call(document.querySelectorAll('[data-testid="product-price-display-desktop"]'), function(e){ return e.textContent; }),
        booklooker: Array.prototype.map.call(document.querySelectorAll('.productPrices span.price'), function(e){ return e.textContent; }),
        zvab: Array.prototype.map.call(document.querySelectorAll('[data-test-id="item-price"], .item-price, [itemprop="price"]'), function(e){ return e.getAttribute('content') || e.textContent; }),
        rebuy: (document.querySelector('[data-cy="product-price"]') || {}).textContent || null});
    })()
    """

    /// Füllt das Suchfeld der Seite aus und schickt es ab, wie bei einer Eingabe von Hand.
    private static func fillSearch(_ code: String) -> String { """
    (function(code){
      var el = document.querySelector('input[name="query"], input[placeholder*="verkaufst"], input[type=text]');
      if (!el) return 'noinput';
      var set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      el.focus(); set.call(el, code);
      el.dispatchEvent(new Event('input', {bubbles: true}));
      el.dispatchEvent(new Event('change', {bubbles: true}));
      ['keydown', 'keypress', 'keyup'].forEach(function(t){ el.dispatchEvent(new KeyboardEvent(t, {key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true})); });
      var f = el.closest('form');
      if (f && f.requestSubmit) { f.requestSubmit(); }
      else { var b = el.parentElement && el.parentElement.querySelector('button'); if (b) b.click(); }
      return 'ok';
    })('\(code)')
    """ }

    /// nil = nichts gefunden (kein Angebot / kein Ankauf).
    @MainActor
    static func probe(_ service: Service, barcode: String) async -> Result? {
        let code = isbn13(barcode)
        guard code.count == 13, let url = service.url(code: code) else { return nil }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 900), configuration: config)
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17 Safari/605.1.15"
        web.load(URLRequest(url: url, timeoutInterval: 20))
        defer { web.stopLoading() }
        var last: [Double] = []
        var stable = 0
        var submitted = false
        var seen = ""
        diagnostics[service] = nil
        for tick in 0..<40 {
            try? await Task.sleep(for: .milliseconds(500))
            guard let json = try? await web.evaluateJavaScript(script) as? String,
                  let d = json.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let text = o["text"] as? String else { continue }
            seen = "\((o["href"] as? String) ?? "") – " + text.replacingOccurrences(of: "\n", with: " ").prefix(160)
            // rebuy: Suchfeld auf der Startseite ausfüllen und abschicken (einmal, sobald das Feld da ist).
            if service == .rebuy, !submitted, let href = o["href"] as? String,
               href.range(of: #"_\d+(?:[/?#]|$)"#, options: .regularExpression) == nil,
               let r = try? await web.evaluateJavaScript(fillSearch(code)) as? String, r == "ok" {
                submitted = true
                continue
            }
            _ = tick
            // rebuy: Die Suche führt zu einer Produktseite (/verkaufen/buecher/titel_12345); steht noch eine Trefferliste da, dorthin springen.
            if service == .rebuy, let href = o["href"] as? String,
               href.range(of: #"_\d+(?:[/?#]|$)"#, options: .regularExpression) == nil,
               let link = o["link"] as? String, let next = URL(string: link) {
                web.load(URLRequest(url: next, timeoutInterval: 20))
                last = []; stable = 0
                continue
            }
            // Auf der Trefferliste (noch kein Produkt) keine Beträge lesen.
            if service == .rebuy, let href = o["href"] as? String, href.range(of: #"_\d+(?:[/?#]|$)"#, options: .regularExpression) == nil { continue }
            // rebuy: Der Ankaufspreis steht im Element data-cy="product-price" (z. B. „4,44 €“).
            if service == .rebuy, let t = o["rebuy"] as? String, let v = MomoxPrice.number(t) {
                return Result(service: service, price: v, count: 1, url: web.url ?? url)
            }
            // medimops (data-testid="product-price-display-desktop") und Booklooker (.productPrices span.price): der niedrigste Treffer zählt.
            if service == .medimops || service == .booklooker || service == .zvab {
                let list = ((o[service.rawValue] as? [String]) ?? []).compactMap { MomoxPrice.number($0) }
                if let v = list.min() {
                    if list == last { stable += 1 } else { stable = 0; last = list }
                    if stable >= 1 { return Result(service: service, price: v, count: list.count, url: web.url ?? url) }
                }
                continue
            }
            if service == .rebuy { continue }   // bei rebuy zählt nur das Preis-Element, kein Raten im Text
            let prices = amounts(in: text, service: service)
            guard !prices.isEmpty else { continue }
            // Warten, bis sich die gefundenen Preise zweimal hintereinander nicht mehr ändern (Seite lädt nach).
            if prices == last { stable += 1 } else { stable = 0; last = prices }
            if stable >= 2 { break }
        }
        guard !last.isEmpty else { diagnostics[service] = seen.isEmpty ? String(localized: "Seite nicht geladen") : seen; return nil }
        let finalURL = web.url ?? url
        let price = service.isBuyback ? last[0] : (last.min() ?? last[0])
        return Result(service: service, price: price, count: last.count, url: finalURL)
    }

    /// Beträge aus dem Seitentext; Zeilen zu Versand, Porto oder Gratis-Grenzen zählen nicht.
    static func amounts(in text: String, service: Service) -> [Double] {
        let skip = ["versand", "porto", "ab einem", "ab 20", "ab 25", "ab 30", "gutschein", "mindestbestellwert", "bestellwert", "spare", "ersparnis"]
        guard let re = try? NSRegularExpression(pattern: #"(\d{1,4}(?:\.\d{3})*,\d{2})\s*(?:€|EUR)"#) else { return [] }
        var out: [Double] = []
        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine)
            let lower = line.lowercased()
            if skip.contains(where: lower.contains) { continue }
            if service.isBuyback && !(lower.contains("zahl") || lower.contains("ankauf") || lower.contains("erhält") || lower.contains("auszahlung") || lower.contains("€")) { continue }
            for m in re.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                guard let r = Range(m.range(at: 1), in: line),
                      let v = Double(line[r].replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")),
                      v >= 0.5 else { continue }
                out.append(v)
            }
        }
        return out
    }
}
