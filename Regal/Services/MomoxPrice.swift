import Foundation
import WebKit

/// Liest den Ankaufspreis von momox.de. Die Seite https://www.momox.de/offer/<ISBN> baut den Preis erst im Browser auf,
/// deshalb lädt Regal sie unsichtbar in einer eigenen Web-Ansicht, wartet auf den Preis und liest ihn aus.
/// Es gibt keine offizielle Schnittstelle; ändert momox die Seite, liefert der Abruf nichts.
enum MomoxPrice {
    struct Offer { let price: Double; let url: URL }

    enum Failure: LocalizedError {
        case timeout
        var errorDescription: String? { String(localized: "momox hat keinen Preis geliefert (Seitenaufbau geändert oder keine Verbindung?).") }
    }

    private static let script = """
    (function(){
      var b = document.querySelector('.searchresult-price-block');
      var s = b && b.querySelector('span.text-blackRedesign');
      return JSON.stringify({price: s ? s.textContent : null, body: document.body ? document.body.innerText.slice(0, 4000) : ''});
    })()
    """

    /// nil = momox kauft diesen Titel nicht an.
    @MainActor
    static func offer(barcode: String) async throws -> Offer? {
        let code = barcode.filter { $0.isNumber || $0 == "X" || $0 == "x" }
        guard code.count == 10 || code.count == 13, let url = URL(string: "https://www.momox.de/offer/\(code)") else { return nil }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 900), configuration: config)
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17 Safari/605.1.15"
        web.load(URLRequest(url: url, timeoutInterval: 20))
        var body = ""
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(500))
            guard let json = try? await web.evaluateJavaScript(script) as? String,
                  let d = json.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            if let text = o["price"] as? String, let price = number(text) { web.stopLoading(); return Offer(price: price, url: url) }
            body = (o["body"] as? String) ?? ""
        }
        web.stopLoading()
        let lower = body.lowercased()
        if lower.contains("leider") || lower.contains("nicht an") || lower.contains("kein ankauf") { return nil }
        throw Failure.timeout
    }

    /// „4,58 €“ → 4.58
    static func number(_ text: String) -> Double? {
        let digits = text.filter { $0.isNumber || $0 == "," || $0 == "." }
        return Double(digits.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
    }
}
