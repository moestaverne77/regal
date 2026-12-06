import SwiftData
import SwiftUI

/// Verkaufssuche: Artikel zum Verkauf markieren und sehen, wo es den besten Preis gibt.
struct SellView: View {
    let items: [Item]
    @State private var onlyMarked = true
    @State private var search = ""
    @State private var selectedID: PersistentIdentifier?
    @State private var quotes: [String: [ValueEstimate]] = [:]
    @State private var loading: Set<String> = []
    @State private var status: String?
    @State private var listingItem: Item?

    private var list: [Item] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return items
            .filter { !onlyMarked || $0.forSale }
            .filter { q.isEmpty || $0.matches(q) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    private var marked: [Item] { items.filter(\.forSale) }
    private var selected: Item? { list.first { $0.id == selectedID } }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                controls
                Divider()
                if list.isEmpty {
                    ContentUnavailableView(onlyMarked ? String(localized: "Nichts zum Verkauf markiert") : String(localized: "Keine Treffer"),
                                           systemImage: "tag",
                                           description: Text(onlyMarked ? String(localized: "Schalte „Alle Artikel“ ein und hake an, was du verkaufen möchtest.") : ""))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(list, selection: $selectedID) { item in row(item).tag(item.id) }
                }
            }
            .frame(minWidth: 320, idealWidth: 380, maxWidth: 460, maxHeight: .infinity, alignment: .top)
            Divider()
            Group {
                if let item = selected { detail(item) }
                else {
                    ContentUnavailableView("Artikel wählen", systemImage: "eurosign.arrow.circlepath",
                                           description: Text("Wähle links einen Artikel, um Preise und Verkaufsorte zu vergleichen."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .sheet(item: $listingItem) { ListingSheet(item: $0, suggestedPrice: bestPrice(for: $0)) }
    }

    // MARK: Liste

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Anzeige", selection: $onlyMarked) {
                Text("Zum Verkauf markiert (\(marked.count))").tag(true)
                Text("Alle Artikel").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden()
            TextField("Artikel suchen", text: $search).textFieldStyle(.roundedBorder)
            HStack {
                Button("Alle markierten abgleichen", systemImage: "arrow.triangle.2.circlepath") { Task { await compareAll() } }
                    .disabled(marked.isEmpty || !loading.isEmpty)
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
            Button("Strichcodes der markierten kopieren (für rebuy / momox)", systemImage: "barcode") {
                ListingBuilder.copy(ListingBuilder.barcodeList(marked))
                status = String(localized: "\(marked.filter { !$0.barcode.isEmpty }.count) Strichcodes in der Zwischenablage.")
            }
            .disabled(marked.isEmpty)
        }
        .padding(12)
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 10) {
            Toggle("Zu verkaufen", isOn: Binding(get: { item.forSale }, set: { item.forSale = $0 }))
                .toggleStyle(.checkbox).labelsHidden()
            CoverView(item: item).frame(width: 32, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text(item.creator).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if loading.contains(item.uid) { ProgressView().controlSize(.small) }
            else if let best = bestPrice(for: item) {
                Text(best.formatted(.currency(code: "EUR"))).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Detail

    private func detail(_ item: Item) -> some View {
        let q = quotes[item.uid] ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    CoverView(item: item).frame(width: 80, height: 112)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.title2.bold())
                        if !item.creator.isEmpty { Text(item.creator).foregroundStyle(.secondary) }
                        if !item.barcode.isEmpty { Text("EAN/ISBN \(item.barcode)").font(.caption).foregroundStyle(.secondary) }
                        Toggle("Zu verkaufen", isOn: Binding(get: { item.forSale }, set: { item.forSale = $0 }))
                            .padding(.top, 4)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Aktuelle Marktpreise").font(.headline)
                        Spacer()
                        Button(loading.contains(item.uid) ? String(localized: "Suche läuft …") : String(localized: "Preise abrufen"), systemImage: "magnifyingglass") {
                            Task { await compare(item) }
                        }
                        .disabled(loading.contains(item.uid))
                    }
                    if !ValueSources.isConfigured {
                        Text("Für Live-Preise trage in den Einstellungen einen eBay-Zugang oder Discogs-Token ein. Die Vergleichslinks unten funktionieren auch ohne.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else if q.isEmpty {
                        Text(quotes[item.uid] == nil ? String(localized: "Noch nicht abgefragt.") : String(localized: "Keine passenden Angebote gefunden."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(q.enumerated()), id: \.offset) { _, e in quoteRow(e) }
                    if let best = recommendation(q) {
                        Label(best, systemImage: "star.fill").font(.callout).foregroundStyle(.orange)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Wo verkaufen?").font(.headline)
                    Text("Preise stehen erst nach dem Öffnen auf der Seite. Ankaufsportale zahlen sofort, aber meist weniger als Marktplätze.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(SellLinks.all(for: item)) { l in
                        Button { WebPreview.shared.open(l.url, title: l.name, item: item) } label: {
                            HStack {
                                Image(systemName: l.symbol).frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(l.name)
                                    Text(l.note).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right.square").foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }

                Button("Inserat vorbereiten und einstellen …", systemImage: "square.and.arrow.up") { listingItem = item }
                    .buttonStyle(.borderedProminent)

                Button("Verkaufstext kopieren", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.saleText, forType: .string)
                }
            }
            .padding(20)
        }
    }

    private func quoteRow(_ e: ValueEstimate) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(e.source)
                Text(e.count == 1 ? String(localized: "1 Angebot") : String(localized: "\(e.count) Angebote")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if e.low == e.high {
                Text(e.median.formatted(.currency(code: "EUR"))).monospacedDigit().bold()
            } else {
                VStack(alignment: .trailing) {
                    Text(e.median.formatted(.currency(code: "EUR"))).monospacedDigit().bold()
                    Text("\(e.low.formatted(.currency(code: "EUR"))) – \(e.high.formatted(.currency(code: "EUR")))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    // MARK: Logik

    private func bestPrice(for item: Item) -> Double? {
        quotes[item.uid]?.map(\.median).max() ?? item.valueMedian
    }

    private func recommendation(_ q: [ValueEstimate]) -> String? {
        guard let best = q.max(by: { $0.median < $1.median }) else { return nil }
        return String(localized: "Beste Aussicht: \(best.source) – etwa \(best.median.formatted(.currency(code: "EUR")))")
    }

    private func compare(_ item: Item) async {
        loading.insert(item.uid)
        let q = await EbayValueService.shared.quotes(title: item.title, creator: item.creator,
                                                     barcode: item.barcode, discogsID: item.discogsID)
        quotes[item.uid] = q
        if let best = q.max(by: { $0.median < $1.median }) {
            item.valueLow = best.low; item.valueMedian = best.median; item.valueHigh = best.high
            item.valueCount = best.count; item.valueSource = best.source; item.valueUpdatedAt = .now
        }
        loading.remove(item.uid)
    }

    private func compareAll() async {
        let todo = marked
        for (n, item) in todo.enumerated() {
            status = "\(n + 1)/\(todo.count)"
            await compare(item)
            try? await Task.sleep(for: .milliseconds(1100))
        }
        status = String(localized: "Fertig")
    }
}

/// Vergleichslinks mit vorausgefüllter Suche (ISBN/EAN, sonst Titel und Autor).
enum SellLinks {
    struct Link: Identifiable {
        let name: String, note: String, symbol: String, url: URL
        var id: String { name }
    }

    static func all(for item: Item) -> [Link] {
        let text = "\(item.title) \(item.creator)".trimmingCharacters(in: .whitespaces)
        let code = item.barcode.trimmingCharacters(in: .whitespaces)
        let key = code.isEmpty ? text : code
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }
        func link(_ name: String, _ note: String, _ symbol: String, _ s: String) -> Link? {
            URL(string: s).map { Link(name: name, note: note, symbol: symbol, url: $0) }
        }
        var l: [Link?] = []
        switch item.kind {
        case .book:
            l += [link("momox", String(localized: "Ankauf zum Festpreis – Barcode eingeben, sofort Preis"), "shippingbox", "https://www.momox.de/verkaufen/"),
                  link("rebuy", String(localized: "Ankauf zum Festpreis"), "shippingbox", "https://www.rebuy.de/verkaufen/suchen?q=\(enc(key))")]
        case .cd, .lp, .dvd, .bluray, .game:
            l += [link("rebuy", String(localized: "Ankauf zum Festpreis"), "shippingbox", "https://www.rebuy.de/verkaufen/suchen?q=\(enc(key))"),
                  link("momox", String(localized: "Ankauf zum Festpreis"), "shippingbox", "https://www.momox.de/verkaufen/")]
        default: break
        }
        if [.book, .cd, .lp, .dvd, .bluray, .game].contains(item.kind) {
            l += [link("medimops", String(localized: "Gebrauchtshop: zeigt, wofür andere dasselbe verkaufen (Orientierung für deinen Preis)"), "tag",
                       "https://www.medimops.de/produkte-C0/?fcIsSearch=1&searchValue=\(enc(key))")]
        }
        l += [link(String(localized: "eBay – verkaufte Artikel"), String(localized: "Was andere wirklich bezahlt haben"), "checkmark.seal",
                   "https://www.ebay.de/sch/i.html?_nkw=\(enc(key))&LH_Sold=1&LH_Complete=1"),
              link(String(localized: "eBay – aktuelle Angebote"), String(localized: "Konkurrenz und Startpreise"), "cart",
                   "https://www.ebay.de/sch/i.html?_nkw=\(enc(key))"),
              link("Kleinanzeigen", String(localized: "Privat, ohne Gebühren, Abholung möglich"), "megaphone",
                   "https://www.kleinanzeigen.de/s-suchanfrage.html?keywords=\(enc(key))"),
              link("Amazon Marketplace", String(localized: "Gebrauchtpreise der Händler"), "shippingbox.circle",
                   "https://www.amazon.de/s?k=\(enc(key))")]
        if item.kind == .book {
            l += [link("Booklooker", String(localized: "Bücher-Marktplatz"), "books.vertical",
                       "https://www.booklooker.de/B%C3%BCcher/Angebote/\(code.isEmpty ? "titel=\(enc(item.title))" : "isbn=\(enc(code))")"),
                  link("ZVAB", String(localized: "Antiquariat, gut für Älteres und Seltenes"), "book.closed",
                       "https://www.zvab.com/servlet/SearchResults?\(code.isEmpty ? "tn=\(enc(item.title))" : "isbn=\(enc(code))")")]
        }
        if item.kind == .lp || item.kind == .cd {
            l += [link(String(localized: "Discogs Marktplatz"), String(localized: "Für Platten und CDs oft der beste Preis"), "opticaldisc",
                       "https://www.discogs.com/sell/list?q=\(enc(key))")]
        }
        return l.compactMap { $0 }
    }
}
