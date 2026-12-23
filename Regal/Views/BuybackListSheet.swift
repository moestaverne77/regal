import SwiftUI

/// Alle zum Verkauf markierten Artikel mit den Festpreisen der Ankaufsdienste nebeneinander.
struct BuybackListSheet: View {
    let items: [Item]
    let refresh: (Item) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var running = false
    @State private var progress = ""
    @State private var pending: SellPending?

    struct SellPending: Identifiable {
        let id = UUID()
        let item: Item
        let offer: StoredOffer
    }

    private var services: [String] {
        var names: [String] = []
        for o in items.flatMap(\.priceOffers) where o.buyback && !names.contains(o.name) { names.append(o.name) }
        return names.sorted()
    }
    private var total: Double { items.compactMap { $0.bestBuyback?.price }.reduce(0, +) }
    private func offer(_ item: Item, _ name: String) -> StoredOffer? { item.priceOffers.first { $0.buyback && $0.name == name } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Ankauf-Liste").font(.headline)
                Spacer()
                if running { ProgressView().controlSize(.small); Text(progress).font(.caption).foregroundStyle(.secondary) }
                Button("Preise abrufen", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(running)
                Button("Strichcodes kopieren", systemImage: "barcode") { ListingBuilder.copy(ListingBuilder.barcodeList(items)) }
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
            Divider()
            List(items) { item in
                HStack(spacing: 10) {
                    CoverView(item: item).frame(width: 30, height: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).lineLimit(1)
                        Text(item.barcode.isEmpty ? String(localized: "ohne Strichcode") : item.barcode).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ForEach(services, id: \.self) { name in
                        let o = offer(item, name)
                        VStack(spacing: 0) {
                            Text(o.map { $0.price.formatted(.currency(code: "EUR")) } ?? "–")
                                .monospacedDigit()
                                .bold(o != nil && o?.price == item.bestBuyback?.price)
                                .foregroundStyle(o != nil && o?.price == item.bestBuyback?.price ? Color.green : Color.primary)
                            Text(name).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 70)
                    }
                    Menu("Verkauft") {
                        ForEach(item.priceOffers.filter(\.buyback), id: \.self) { o in
                            Button("An \(o.name) für \(o.price.formatted(.currency(code: "EUR")))") { pending = SellPending(item: item, offer: o) }
                        }
                    }
                    .fixedSize().disabled(item.bestBuyback == nil)
                }
            }
            .overlay { if services.isEmpty { ContentUnavailableView("Noch keine Preise", systemImage: "eurosign.circle", description: Text("Mit „Preise abrufen“ holt Regal die Festpreise von momox und rebuy für alle Artikel in der Liste.")) } }
            Divider()
            HStack {
                Text("Wenn du jeden Artikel beim besten Ankäufer verkaufst:").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text(total.formatted(.currency(code: "EUR"))).font(.title3.bold()).monospacedDigit()
            }
            .padding(12)
        }
        .frame(minWidth: 720, minHeight: 480)
        .confirmationDialog("Als verkauft eintragen?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { p in
            Button("Als an \(p.offer.name) verkauft eintragen") { ItemUndo.shared.change(String(localized: "Verkauf"), [p.item]) { p.item.sell(to: p.offer) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { p in
            Text("„\(p.item.title)“ für \(p.offer.price.formatted(.currency(code: "EUR"))) an \(p.offer.name).")
        }
    }

    @MainActor private func load() async {
        running = true; defer { running = false; progress = "" }
        let todo = items.filter { !$0.barcode.isEmpty }
        for (n, item) in todo.enumerated() {
            progress = "\(n + 1)/\(todo.count)"
            await refresh(item)
        }
    }
}
