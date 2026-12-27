import StoreKit
import SwiftUI

/// Trinkgeld über In-App-Käufe (Verbrauchsprodukte). Nur im App-Store-Build und in der iOS-App sichtbar;
/// die GitHub-Version nutzt weiter PayPal. Die Käufe schalten nichts frei.
@MainActor
final class TipJar: ObservableObject {
    static let shared = TipJar()
    static let productIDs = ["de.moestaverne.Regal.tip.small", "de.moestaverne.Regal.tip.medium", "de.moestaverne.Regal.tip.large"]

    enum State: Equatable { case loading, ready, unavailable, purchasing, thanks, failed(String) }

    @Published private(set) var products: [Product] = []
    @Published private(set) var state: State = .loading
    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                _ = self
            }
        }
    }

    func load() async {
        if !products.isEmpty { if state != .thanks { state = .ready }; return }
        state = .loading
        do {
            let found = try await Product.products(for: Self.productIDs).sorted { $0.price < $1.price }
            products = found
            state = found.isEmpty ? .unavailable : .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func buy(_ product: Product) async {
        state = .purchasing
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    state = .thanks
                } else {
                    state = .failed(String(localized: "Der Kauf konnte nicht bestätigt werden."))
                }
            case .userCancelled, .pending:
                state = .ready
            @unknown default:
                state = .ready
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func reset() { if state != .loading { state = products.isEmpty ? .unavailable : .ready } }

    /// Dieselben Namen wie in App Store Connect, damit App und Kaufdialog übereinstimmen.
    static func title(for product: Product) -> String {
        switch product.id {
        case productIDs[0]: String(localized: "Kleiner Kaffee")
        case productIDs[1]: String(localized: "Ein Kaffee")
        default: String(localized: "Großer Kaffee")
        }
    }

    static func symbol(for product: Product) -> String {
        switch product.id {
        case productIDs[0]: "cup.and.saucer"
        case productIDs[1]: "cup.and.saucer.fill"
        default: "mug.fill"
        }
    }
}

struct TipJarView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var tips = TipJar.shared

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.fill").font(.system(size: 36)).foregroundStyle(.pink)
            Text("Gefällt dir Regal?").font(.title2.bold())
            Text("Regal ist kostenlos und wird in der Freizeit gepflegt. Wenn dir die App gefällt, freue ich mich über einen Kaffee. Es wird nichts freigeschaltet – die App bleibt für alle gleich.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            content
            Button("Fertig") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(24)
        .frame(maxWidth: 420)
        .task { await tips.load() }
        .onDisappear { tips.reset() }
    }

    @ViewBuilder private var content: some View {
        switch tips.state {
        case .loading:
            ProgressView().controlSize(.small)
        case .thanks:
            Label("Danke, das freut mich sehr!", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.green)
        case .unavailable:
            Text("Die Trinkgeld-Auswahl ist gerade nicht verfügbar. Bitte versuche es später noch einmal.")
                .font(.callout).foregroundStyle(.secondary)
        case .failed(let message):
            Text(message).font(.callout).foregroundStyle(.red)
            Button("Erneut versuchen") { Task { await tips.load() } }
        case .ready, .purchasing:
            VStack(spacing: 8) {
                ForEach(tips.products, id: \.id) { product in
                    Button {
                        Task { await tips.buy(product) }
                    } label: {
                        HStack {
                            Label(TipJar.title(for: product), systemImage: TipJar.symbol(for: product))
                            Spacer()
                            Text(product.displayPrice).bold()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.pink)
                    .controlSize(.large)
                    .disabled(tips.state == .purchasing)
                }
            }
        }
    }
}
