import Foundation

/// Links zum Unterstützen des Projekts und zu den Projektseiten. Leere Einträge werden nirgends angezeigt.
enum Support {
    struct Link: Identifiable {
        let name: String
        let symbol: String
        let url: URL
        var id: String { name }
    }

    /// Name im „Über Regal“-Fenster.
    static let author = "Moritz Hertel"

    static let payPalMe = "moestaverne"
    static let githubSponsors = ""
    static let koFi = ""
    static let buyMeACoffee = ""

    /// GitHub-Repository für Updates, Hilfe und Fehlermeldungen.
    static let repository = "moestaverne77/regal"
    static var repositoryURL: URL { URL(string: "https://github.com/\(repository)")! }
    static var impressumURL: URL { URL(string: "https://www.moestaverne.eu")! }
    static var issuesURL: URL { URL(string: "https://github.com/\(repository)/issues/new/choose")! }
    static var donateURL: URL? { payPalMe.isEmpty ? nil : URL(string: "https://paypal.me/\(payPalMe)") }

    static var links: [Link] {
        var result: [Link] = []
        func add(_ name: String, _ symbol: String, _ value: String, _ base: String) {
            guard !value.isEmpty, let url = URL(string: base + value) else { return }
            result.append(Link(name: name, symbol: symbol, url: url))
        }
        add("PayPal", "heart.fill", payPalMe, "https://paypal.me/")
        add("GitHub Sponsors", "heart", githubSponsors, "https://github.com/sponsors/")
        add("Ko-fi", "cup.and.saucer", koFi, "https://ko-fi.com/")
        add("Buy Me a Coffee", "cup.and.saucer.fill", buyMeACoffee, "https://buymeacoffee.com/")
        return result
    }
}
