import AppKit
import Foundation

/// Zählt gescannte/aufgenommene Artikel und bittet alle 50 freundlich um eine Spende.
@MainActor
final class DonationPrompt: ObservableObject {
    static let shared = DonationPrompt()
    static let interval = 50

    /// Wartet darauf, angezeigt zu werden (sobald kein Scan-Fenster mehr offen ist).
    @Published var pending = false
    /// Zeigt im Store-Build das Trinkgeld-Fenster (In-App-Käufe) statt eines Spendenlinks.
    @Published var showTips = false
    private let countKey = "scanCount"
    private let mutedKey = "donationPromptMuted"

    var muted: Bool { UserDefaults.standard.bool(forKey: mutedKey) }
    var count: Int { UserDefaults.standard.integer(forKey: countKey) }

    /// Nach jedem erfolgreichen Scan aufrufen.
    func registerScan() {
        let n = count + 1
        UserDefaults.standard.set(n, forKey: countKey)
        if n % Self.interval == 0, !muted, Support.donateURL != nil || Distribution.isAppStore { pending = true }
    }

    func donate() {
        pending = false
        if Distribution.isAppStore { showTips = true; return }
        if let url = Support.donateURL { Platform.open(url) }
    }
    func later() { pending = false }
    func neverAgain() { pending = false; UserDefaults.standard.set(true, forKey: mutedKey) }
}
