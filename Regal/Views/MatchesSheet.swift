import SwiftUI

struct MatchesRequest: Identifiable {
    let id = UUID()
    let offer: StoredOffer
    let item: Item
}

/// Liste aller gefundenen Einzelangebote eines Anbieters (z. B. Kleinanzeigen), günstigstes zuerst.
struct MatchesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let offer: StoredOffer
    let item: Item
    @State private var web: WebPreview.Request?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(offer.name): \((offer.matches ?? []).count) Treffer").font(.headline)
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()
            List(offer.matches ?? []) { m in
                HStack {
                    Text(m.title).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                    Spacer()
                    Text(m.price.formatted(.currency(code: "EUR"))).monospacedDigit().bold()
                    if let u = URL(string: m.url), !m.url.isEmpty {
                        Button("Öffnen") { web = WebPreview.Request(url: u, title: offer.name, item: item) }
                    }
                }
            }
            Text("Richtwerte aus der Trefferliste; Titel und Preis wie in der Anzeige.")
                .font(.caption).foregroundStyle(.secondary).padding(8)
        }
        .frame(width: 600, height: 480)
        .sheet(item: $web) { WebPreviewSheet(request: $0) }
    }
}
