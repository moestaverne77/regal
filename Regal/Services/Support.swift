import Foundation

/// Links zum Unterstützen des Projekts. Einträge ohne Adresse werden nirgends angezeigt.
/// Eigene Namen hier eintragen (und in .github/FUNDING.yml).
enum Support {
    struct Link: Identifiable {
        let name: String
        let symbol: String
        let url: URL
        var id: String { name }
    }

    static let githubSponsors = "moestaverne77"
    static let koFi = ""
    static let buyMeACoffee = ""
    static let payPalMe = ""

    static var links: [Link] {
        var result: [Link] = []
        func add(_ name: String, _ symbol: String, _ value: String, _ base: String) {
            guard !value.isEmpty, let url = URL(string: base + value) else { return }
            result.append(Link(name: name, symbol: symbol, url: url))
        }
        add("GitHub Sponsors", "heart", githubSponsors, "https://github.com/sponsors/")
        add("Ko-fi", "cup.and.saucer", koFi, "https://ko-fi.com/")
        add("Buy Me a Coffee", "cup.and.saucer.fill", buyMeACoffee, "https://buymeacoffee.com/")
        add("PayPal", "eurosign.circle", payPalMe, "https://paypal.me/")
        return result
    }
}
