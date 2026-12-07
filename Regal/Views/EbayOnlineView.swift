import SwiftUI

/// Übersicht der bei eBay eingestellten Artikel mit Aufrufen und Beobachtern.
struct EbayOnlineView: View {
    let items: [Item]
    @State private var stats: [String: EbayListing.Stats] = [:]
    @State private var errors: [String: String] = [:]
    @State private var loading = false
    @State private var lastLoad: Date?

    private var sorted: [Item] { items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Text(summary).font(.callout).foregroundStyle(.secondary)
                Spacer()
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
                List(sorted) { item in row(item) }.listStyle(.inset)
            }
        }
        .task { if lastLoad == nil { await load() } }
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
        let s = stats[id]
        return HStack(spacing: 12) {
            CoverView(item: item).frame(width: 36, height: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).lineLimit(1)
                if let e = errors[id] {
                    Text(e).font(.caption).foregroundStyle(.red).lineLimit(2)
                } else if let s {
                    Text(statusText(s)).font(.caption).foregroundStyle(s.isActive ? Color.green : Color.secondary)
                } else {
                    Text("Wird geladen …").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let s, s.isActive || s.views != nil || s.watchers != nil {
                metric("eye", s.views, String(localized: "Aufrufe"))
                metric("heart", s.watchers, String(localized: "Beobachter"))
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
        if let p = s.price { parts.append(p.formatted(.currency(code: "EUR"))) }
        return parts.joined(separator: " · ")
    }

    @MainActor private func load() async {
        loading = true
        defer { loading = false; lastLoad = .now }
        for item in sorted {
            guard let id = item.ebayListingID else { continue }
            do { stats[id] = try await EbayListing.shared.stats(listingID: id); errors[id] = nil }
            catch { errors[id] = error.localizedDescription }
        }
    }
}
