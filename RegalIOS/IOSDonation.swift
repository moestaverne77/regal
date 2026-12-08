import SwiftUI

/// Zählt gescannte Artikel und bittet alle 50 freundlich um ein Trinkgeld (wie am Mac).
@MainActor
final class IOSDonation: ObservableObject {
    static let shared = IOSDonation()
    static let interval = 50
    @Published var pending = false
    @Published var showTips = false
    private let countKey = "scanCount"
    private let mutedKey = "donationPromptMuted"

    var count: Int { UserDefaults.standard.integer(forKey: countKey) }
    private var muted: Bool { UserDefaults.standard.bool(forKey: mutedKey) }

    /// Nach jedem per Strichcode oder Suche hinzugefügten Artikel aufrufen.
    func registerScan() {
        let n = count + 1
        UserDefaults.standard.set(n, forKey: countKey)
        if n % Self.interval == 0, !muted { pending = true }
    }
    func tip() { pending = false; showTips = true }
    func later() { pending = false }
    func neverAgain() { pending = false; UserDefaults.standard.set(true, forKey: mutedKey) }
}

/// Immer sichtbarer Knopf am Ende der Startliste.
struct SupportButton: View {
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Button { IOSDonation.shared.showTips = true } label: {
                Label("Regal unterstützen", systemImage: "heart.fill")
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.pink)
            .padding(12)
        }
        .background(.regularMaterial)
    }
}

extension View {
    /// Trinkgeld-Fenster und die freundliche Frage nach 50 Scans.
    func donationPrompts() -> some View { modifier(DonationPromptsModifier()) }
}

private struct DonationPromptsModifier: ViewModifier {
    @ObservedObject private var donation = IOSDonation.shared
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $donation.showTips) { TipJarView() }
            .alert("Gefällt dir Regal?", isPresented: Binding(get: { donation.pending }, set: { if !$0 { donation.later() } })) {
                Button("Trinkgeld geben ☕️") { donation.tip() }
                Button("Später", role: .cancel) { donation.later() }
                Button("Nicht mehr fragen") { donation.neverAgain() }
            } message: {
                Text("Du hast schon \(donation.count) Artikel eingescannt – schön! Regal ist kostenlos und wird in der Freizeit gepflegt. Wenn dir die App gefällt, freue ich mich über ein kleines Trinkgeld. Es ist freiwillig und schaltet nichts frei.")
            }
    }
}
