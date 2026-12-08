import SwiftUI

/// Übersicht der bei Discogs eingestellten Artikel; prüft Stand und Bestellungen und trägt Verkäufe ein.
struct DiscogsOnlineView: View {
    @Environment(\.modelContext) private var context
    let items: [Item]
    var search = ""

    @State private var states: [Int: DiscogsListing.Status] = [:]
    @State private var gone: Set<Int> = []
    @State private var errors: [Int: String] = [:]
    @State private var loading = false
    @State private var message: String?
    @State private var toEnd: Item?
    @State private var endError: String?

    private var sorted: [Item] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let base = q.isEmpty ? items : items.filter { $0.matches(q) }
        return base.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Text(message ?? String(localized: "\(items.count) Inserate")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Aktualisieren und Verkäufe prüfen", systemImage: "arrow.clockwise") { Task { await load() } }
                    .disabled(loading || !DiscogsListing.isConfigured)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.bar)
            if !DiscogsListing.isConfigured {
                ContentUnavailableView("Kein Discogs-Token", systemImage: "key",
                                       description: Text("Trage den Token in den Einstellungen ein."))
            } else if items.isEmpty {
                ContentUnavailableView("Noch nichts bei Discogs eingestellt", systemImage: "opticaldisc",
                                       description: Text("Artikel, die du über „Bei Discogs einstellen“ anlegst, erscheinen hier."))
            } else if sorted.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                List(sorted) { row($0) }.listStyle(.inset)
            }
        }
        .task { if DiscogsListing.isConfigured && states.isEmpty { await load() } }
        .confirmationDialog("Inserat bei Discogs beenden?", isPresented: Binding(get: { toEnd != nil }, set: { if !$0 { toEnd = nil } }), titleVisibility: .visible) {
            Button("Beenden", role: .destructive) { if let i = toEnd { Task { await end(i) } } }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Das Inserat wird bei Discogs gelöscht. Der Artikel bleibt in Regal.") }
        .alert("Beenden fehlgeschlagen", isPresented: Binding(get: { endError != nil }, set: { if !$0 { endError = nil } })) {
            Button("OK") {}
        } message: { Text(endError ?? "") }
    }

    private func row(_ item: Item) -> some View {
        let id = item.discogsListingID ?? 0
        let s = states[id]
        return HStack(spacing: 12) {
            CoverView(item: item).frame(width: 36, height: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).lineLimit(1)
                if let e = errors[id] { Text(e).font(.caption).foregroundStyle(.red).lineLimit(2) }
                else if gone.contains(id) { Text("Nicht mehr bei Discogs").font(.caption).foregroundStyle(.orange) }
                else if let s { Text(s.isActive ? String(localized: "Online") : (s.isDraft ? String(localized: "Entwurf") : s.status))
                    .font(.caption).foregroundStyle(s.isActive ? Color.green : Color.secondary) }
                else { Text("Wird geladen …").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if let p = s?.price {
                Text(p.formatted(.currency(code: "EUR"))).font(.title3.monospacedDigit()).frame(minWidth: 80)
            }
            if gone.contains(id) {
                Button("Als verkauft eintragen") { markSold(item, price: s?.price, buyer: "") }.buttonStyle(.borderedProminent)
                Button("Aus Liste entfernen") { clear(item) }
            } else {
                Button("Beenden …") { toEnd = item }
            }
            Button("Ansehen") {
                if let url = URL(string: "https://www.discogs.com/sell/item/\(id)") { WebPreview.shared.open(url, title: "Discogs", item: item) }
            }
        }
        .padding(.vertical, 3)
    }

    private func clear(_ item: Item) { item.discogsListingID = nil; try? context.save() }

    private func markSold(_ item: Item, price: Double?, buyer: String, date: Date? = nil) {
        item.soldAt = date ?? .now; item.soldPrice = price; item.soldTo = buyer.isEmpty ? "Discogs" : "Discogs (\(buyer))"
        item.forSale = false; item.discogsListingID = nil
        try? context.save()
    }

    @MainActor private func end(_ item: Item) async {
        guard let id = item.discogsListingID else { return }
        loading = true; defer { loading = false }
        do { try await DiscogsListing.delete(id: id); clear(item) } catch { endError = error.localizedDescription }
    }

    /// Prüft jedes Inserat; ist es weg und taucht in den Bestellungen auf, wird es als verkauft eingetragen.
    @MainActor private func load() async {
        loading = true; message = String(localized: "Prüfe Discogs …")
        defer { loading = false }
        var sales: [Int: DiscogsListing.Sale] = [:]
        do { for s in try await DiscogsListing.recentSales() { sales[s.listingID] = s } }
        catch { message = error.localizedDescription }
        var sold = 0
        for item in sorted {
            guard let id = item.discogsListingID else { continue }
            if let sale = sales[id] {
                markSold(item, price: sale.price, buyer: sale.buyer, date: sale.date); sold += 1; continue
            }
            do {
                if let s = try await DiscogsListing.status(id: id) { states[id] = s; gone.remove(id) } else { gone.insert(id) }
                errors[id] = nil
            } catch { errors[id] = error.localizedDescription }
            try? await Task.sleep(for: .milliseconds(1100))
        }
        message = sold > 0 ? String(localized: "\(sold) Verkäufe automatisch eingetragen.") : nil
    }
}
