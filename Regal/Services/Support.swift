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
    static var guideURL: URL { URL(string: "https://github.com/\(repository)/blob/main/docs/ZUGAENGE.md")! }
    static var issuesURL: URL { URL(string: "https://github.com/\(repository)/issues/new/choose")! }
    /// Vorbereitetes GitHub-Issue mit Version und macOS – ohne persönliche Daten. Gesendet wird erst, wenn der Nutzer auf GitHub selbst absendet.
    static var feedbackURL: URL {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let body = String(localized: """
        **Was gefällt dir? Was fehlt oder funktioniert nicht?**


        ---
        Regal \(version) (\(build)) · macOS \(os)
        """)
        var c = URLComponents(string: "https://github.com/\(repository)/issues/new")!
        c.queryItems = [URLQueryItem(name: "title", value: String(localized: "Feedback: ")),
                        URLQueryItem(name: "body", value: body),
                        URLQueryItem(name: "labels", value: "feedback")]
        return c.url!
    }
    static var donateURL: URL? { Distribution.isAppStore || payPalMe.isEmpty ? nil : URL(string: "https://paypal.me/\(payPalMe)") }

    static var links: [Link] {
        var result: [Link] = []
        if Distribution.isAppStore { return result }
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
