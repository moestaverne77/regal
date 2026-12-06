import AppKit
import Foundation

/// Fragt GitHub nach einer neueren Version. Gebaut wird dafür nichts: Die fertige App hängt als ZIP an
/// der Veröffentlichung (Release); „Herunterladen“ öffnet diesen Download im Browser.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct Message: Equatable {
        var title: String
        var text: String
        var downloadURL: URL?
    }

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: URL
        let prerelease: Bool
        let assets: [Asset]
    }

    @Published var message: Message?
    @Published var isChecking = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// `silent`: Beim automatischen Prüfen nur melden, wenn es etwas Neues gibt.
    func check(silent: Bool) async {
        guard !Distribution.isAppStore, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        UserDefaults.standard.set(Date.now, forKey: "lastUpdateCheck")

        guard let url = URL(string: "https://api.github.com/repos/\(Support.repository)/releases/latest") else { return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Regal/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else {
            if !silent { message = Message(title: String(localized: "Keine Verbindung"), text: String(localized: "Die Suche nach Updates ist fehlgeschlagen. Bitte prüfe deine Internetverbindung.")) }
            return
        }
        guard http.statusCode == 200, let release = try? JSONDecoder().decode(Release.self, from: data) else {
            if !silent {
                message = Message(title: String(localized: "Noch keine Veröffentlichung"),
                                  text: http.statusCode == 404 ? String(localized: "Es gibt bisher keine fertige Version zum Herunterladen.")
                                                               : String(localized: "GitHub hat nicht geantwortet (Code \(http.statusCode))."))
            }
            return
        }
        let latest = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        if Self.isNewer(latest, than: Self.currentVersion), !release.prerelease {
            // Beim automatischen Prüfen jede Version nur einmal melden (manuelle Suche meldet immer).
            if silent, UserDefaults.standard.string(forKey: "lastNotifiedVersion") == latest { return }
            UserDefaults.standard.set(latest, forKey: "lastNotifiedVersion")
            let zip = release.assets.first { $0.name.lowercased().hasSuffix(".zip") }?.browser_download_url
            let notes = (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            message = Message(title: String(localized: "Version \(latest) ist verfügbar"),
                              text: String(localized: "Du nutzt Version \(Self.currentVersion).\n\n") + (notes.isEmpty ? "" : String(notes.prefix(600))),
                              downloadURL: zip ?? release.html_url)
        } else if !silent {
            message = Message(title: String(localized: "Regal ist aktuell"), text: String(localized: "Du nutzt die neueste Version (\(Self.currentVersion))."))
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        let y = b.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Bei jedem Start; eine neue Version wird nur einmal gemeldet.
    func checkOnLaunchIfDue() async {
        guard !Distribution.isAppStore, UserDefaults.standard.object(forKey: "autoUpdateCheck") as? Bool ?? true else { return }
        await check(silent: true)
    }
}
