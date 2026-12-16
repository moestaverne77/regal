import SwiftUI

/// Übersicht der bei eBay eingestellten Artikel mit Aufrufen und Beobachtern.
struct EbayOnlineView: View {
    @Environment(\.modelContext) private var context
    let items: [Item]
    var search = ""

    enum Order: String, CaseIterable, Identifiable {
        case title, price, views, watchers, added
        var id: String { rawValue }
        var label: String {
            switch self {
            case .title: String(localized: "Titel")
            case .price: String(localized: "Preis")
            case .views: String(localized: "Aufrufe")
            case .watchers: String(localized: "Beobachter")
            case .added: String(localized: "Zuletzt hinzugefügt")
            }
        }
    }
    @AppStorage("ebayOnlineOrder") private var order = Order.title
    @AppStorage("ebayOnlineDescending") private var descending = false
    @State private var stats: [String: EbayListing.Stats] = [:]
    @State private var errors: [String: String] = [:]
    @State private var loading = false
    @State private var web: WebPreview.Request?
    @State private var lastLoad: Date?
    @State private var connectTask: Task<Void, Never>?
    @State private var reconnectMessage: String?
    @State private var reconnecting = false
    @State private var connected = false

    @State private var toEnd: [Item]?
    @State private var endError: String?

    /// Ein Eintrag je eBay-Angebot (ein Paket besteht aus mehreren Artikeln).
    private var sorted: [Item] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let matching = q.isEmpty ? items : items.filter { $0.matches(q) }
        var seen = Set<String>()
        let base = matching.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }.filter { seen.insert($0.ebayListingID ?? $0.uid).inserted }
        func number(_ i: Item) -> Double {
            let s = stats[i.ebayListingID ?? ""]
            switch order {
            case .price: return s?.price ?? i.ebayPrice ?? -1
            case .views: return Double(s?.views ?? i.ebayViews ?? -1)
            case .watchers: return Double(s?.watchers ?? i.ebayWatchers ?? -1)
            case .added: return i.addedAt.timeIntervalSince1970
            case .title: return 0
            }
        }
        return base.sorted { a, b in
            if order == .title {
                let r = a.title.localizedStandardCompare(b.title) == .orderedAscending
                return descending ? !r : r
            }
            let x = number(a), y = number(b)
            if x == y { return a.title.localizedStandardCompare(b.title) == .orderedAscending }
            return descending ? x > y : x < y
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if loading { ProgressView().controlSize(.small) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                        .help("Aufrufe: die letzten 89 Tage, das ist der längste Zeitraum, den eBay liefert.")
                    if !stats.isEmpty { Text("Aufrufe zählen die letzten 89 Tage, auch bei länger laufenden Festpreis-Angeboten.").font(.caption2).foregroundStyle(.tertiary) }
                    if !loading, !stats.isEmpty, stats.values.allSatisfy({ $0.views == nil }) {
                        HStack(spacing: 6) {
                            Text("Für Aufrufe braucht Regal ein neues Recht von eBay.")
                                .font(.caption).foregroundStyle(.orange)
                            Button("Jetzt neu verbinden") { reconnect() }
                                .buttonStyle(.link).font(.caption)
                        }
                        if let m = reconnectMessage {
                            Text(m).font(.caption).foregroundStyle(.red)
                        }
                    }
                }
                Spacer()
                Menu {
                    Picker("Sortierung", selection: $order) { ForEach(Order.allCases) { Text($0.label).tag($0) } }
                    Divider()
                    Picker("Reihenfolge", selection: $descending) {
                        Text("Aufsteigend").tag(false)
                        Text("Absteigend").tag(true)
                    }
                } label: { Label("Sortieren", systemImage: "arrow.up.arrow.down") }
                    .fixedSize()
                Button("Aktualisieren", systemImage: "arrow.clockwise") { Task { await load() } }
                    .disabled(loading || !EbayListing.isConnected)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.bar)
            if !EbayListing.isConnected {
                ContentUnavailableView("Nicht mit eBay verbunden", systemImage: "link",
                                       description: Text("Verbinde Regal im Verkaufs-Assistenten mit eBay, dann erscheinen hier Aufrufe und Beobachter."))
            } else if items.isEmpty {
                ContentUnavailableView("Noch nichts bei eBay eingestellt", systemImage: "cart",
                                       description: Text("Artikel, die du über „Bei eBay einstellen“ veröffentlichst, erscheinen hier."))
            } else {
                if sorted.isEmpty { ContentUnavailableView.search(text: search) }
                else { List(sorted) { item in row(item) }.listStyle(.inset) }
            }
        }
        .sheet(item: $web, onDismiss: { Task {
            if let t = connectTask { await t.value; connectTask = nil }
            else if reconnecting { reconnectMessage = String(localized: "Die Anmeldung bei eBay wurde nicht abgeschlossen. Bitte erneut versuchen.") }
            reconnecting = false
            await load()
            if reconnectMessage == nil, stats.values.allSatisfy({ $0.views == nil }), connected {
                reconnectMessage = await EbayListing.shared.lastAnalyticsError()
                    ?? String(localized: "Verbunden, aber eBay liefert keine Aufrufe.")
            }
        } }) { WebPreviewSheet(request: $0) }
        .task {
            if lastLoad == nil { await load() }
            if stats.values.allSatisfy({ $0.views == nil }) { reconnectMessage = await EbayListing.shared.lastAnalyticsError() }
        }
        .confirmationDialog("Angebot bei eBay beenden?", isPresented: Binding(get: { toEnd != nil }, set: { if !$0 { toEnd = nil } }), titleVisibility: .visible) {
            Button("Beenden", role: .destructive) { if let g = toEnd { Task { await end(g) } } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Das Angebot wird bei eBay zurückgezogen. Die Artikel bleiben in Regal.")
        }
        .alert("Beenden fehlgeschlagen", isPresented: Binding(get: { endError != nil }, set: { if !$0 { endError = nil } })) {
            Button("OK") {}
        } message: { Text(endError ?? "") }
    }

    private func group(of item: Item) -> [Item] { EbayListing.members(of: item, in: items) }

    /// Übernimmt einen bei eBay verkauften Artikel (oder ein Paket) als verkauft; der Preis wird bei Paketen gleichmäßig verteilt.
    private func markSold(_ group: [Item], price: Double?) {
        let share = price.map { $0 / Double(max(group.count, 1)) }
        for i in group {
            i.soldAt = .now; i.soldPrice = share; i.soldTo = "eBay"; i.forSale = false
            i.ebayListingID = nil; i.ebayStatus = ""; i.ebayViews = nil; i.ebayWatchers = nil; i.ebayPrice = nil; i.ebayCheckedAt = nil
        }
        try? context.save()
    }

    @MainActor private func end(_ group: [Item]) async {
        loading = true; defer { loading = false }
        do {
            _ = try await EbayListing.shared.end(group: group)
            for i in group { i.ebayListingID = nil; i.ebayStatus = ""; i.ebayViews = nil; i.ebayWatchers = nil; i.ebayPrice = nil; i.ebayCheckedAt = nil }
            try? context.save()
        } catch { endError = error.localizedDescription }
    }

    /// Letzter gespeicherter Stand (zeigt sich sofort, bevor die Abfrage fertig ist).
    private static func stored(_ item: Item) -> EbayListing.Stats? {
        guard item.ebayCheckedAt != nil else { return nil }
        return EbayListing.Stats(status: item.ebayStatus, views: item.ebayViews, watchers: item.ebayWatchers, sold: item.ebayStatus == "Completed" ? 1 : 0, price: item.ebayPrice)
    }

    private var summary: String {
        let active = stats.values.filter(\.isActive)
        guard !stats.isEmpty else { return String(localized: "\(items.count) Angebote") }
        let views = active.compactMap(\.views).reduce(0, +)
        let watchers = active.compactMap(\.watchers).reduce(0, +)
        return String(localized: "\(active.count) online · \(views) Aufrufe · \(watchers) Beobachter")
    }

    private func row(_ item: Item) -> some View {
        let id = item.ebayListingID ?? ""
        let s = stats[id] ?? Self.stored(item)
        return HStack(spacing: 12) {
            CoverView(item: item).frame(width: 36, height: 50)
            VStack(alignment: .leading, spacing: 3) {
                let members = group(of: item)
                Text(members.count > 1 ? String(localized: "\(members.count) Artikel: \(item.title) …") : item.title).lineLimit(1)
                if let e = errors[id] {
                    Text(e).font(.caption).foregroundStyle(.red).lineLimit(2)
                } else if let s {
                    Text(statusText(s)).font(.caption).foregroundStyle(s.isActive ? Color.green : Color.secondary)
                } else {
                    Text("Wird geladen …").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let p = s?.price {
                VStack(spacing: 1) {
                    Text(p.formatted(.currency(code: "EUR"))).font(.title3.monospacedDigit())
                    Text("Preis").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(minWidth: 80)
            }
            if let s, s.isActive || s.views != nil || s.watchers != nil {
                metric("eye", s.views, String(localized: "Aufrufe"))
                    .help("Aufrufe der letzten 89 Tage (mehr liefert eBay nicht).")
                metric("heart", s.watchers, String(localized: "Beobachter"))
            }
            if let s, s.status == "Completed", s.sold > 0 {
                Button("Als verkauft eintragen") { markSold(group(of: item), price: s.price) }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Beenden …") { toEnd = group(of: item) }
            }
            Button("Ansehen") {
                if let url = URL(string: "https://www.\(EbayListing.siteDomain)/itm/\(id)") {
                    WebPreview.shared.open(url, title: "eBay", item: item)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func metric(_ symbol: String, _ value: Int?, _ label: String) -> some View {
        VStack(spacing: 1) {
            Label(value.map(String.init) ?? "–", systemImage: symbol).font(.title3.monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minWidth: 72)
    }

    private func statusText(_ s: EbayListing.Stats) -> String {
        var parts: [String] = []
        switch s.status {
        case "Active": parts.append(String(localized: "Online"))
        case "Completed", "Ended": parts.append(s.sold > 0 ? String(localized: "Verkauft") : String(localized: "Beendet"))
        default: parts.append(s.status)
        }
        return parts.joined(separator: " · ")
    }

    private func reconnect() {
        guard let url = EbayListing.consentURL else { return }
        var req = WebPreview.Request(url: url, title: String(localized: "eBay-Anmeldung"))
        req.interceptor = { visited in
            guard let code = EbayListing.authCode(from: visited) else { return false }
            connectTask = Task { @MainActor in
                do {
                    try await EbayListing.shared.connect(code: code)
                    reconnectMessage = nil; connected = true
                } catch { reconnectMessage = error.localizedDescription }
            }
            return true
        }
        reconnecting = true; connected = false
        web = req
    }

    @MainActor private func load() async {
        loading = true
        defer { loading = false; lastLoad = .now }
        for item in sorted {
            guard let id = item.ebayListingID else { continue }
            do {
                let s = try await EbayListing.shared.stats(listingID: id)
                stats[id] = s; errors[id] = nil
                item.ebayStatus = s.status; item.ebayViews = s.views; item.ebayWatchers = s.watchers
                item.ebayPrice = s.price; item.ebayCheckedAt = .now
            }
            catch { errors[id] = error.localizedDescription }
        }
        try? context.save()
    }
}
