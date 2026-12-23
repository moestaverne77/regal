import SwiftData
import SwiftUI

/// Verkaufssuche: Artikel zum Verkauf markieren und sehen, wo es den besten Preis gibt.
struct SellView: View {
    let items: [Item]
    @State private var onlyMarked = true
    @State private var discogsItem: Item?
    @State private var discogsPrice = 0.0
    @State private var discogsStates: [Int: DiscogsListing.Status] = [:]
    @State private var search = ""
    @State private var selectedID: PersistentIdentifier?
    @State private var quotes: [String: [ValueEstimate]] = [:]
    @State private var loading: Set<String> = []
    @State private var status: String?
    @State private var listingItem: Item?
    @State private var momoxNote: [String: String] = [:]
    @State private var pendingSale: PendingSale?
    @State private var showBuybackList = false
    @State private var matchesRequest: MatchesRequest?
    @State private var steps: [String: String] = [:]
    @State private var kleinanzeigenItem: Item?

    struct PendingSale: Identifiable {
        let id = UUID()
        let item: Item
        let offer: StoredOffer
    }
    /// Abgehakte Artikel bleiben sichtbar, bis die Ansicht gewechselt wird – so lässt sich ein Haken zurücksetzen.
    @State private var keepVisible: Set<String> = []

    private var list: [Item] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return items
            .filter { !onlyMarked || $0.forSale || keepVisible.contains($0.uid) }
            .filter { q.isEmpty || $0.matches(q) }
            .sorted { a, b in
                // Mitglieder eines Pakets stehen zusammen, die Gruppe sortiert nach ihrem ersten Titel.
                let ka = groupKey(a), kb = groupKey(b)
                if ka != kb { return ka.localizedStandardCompare(kb) == .orderedAscending }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
    }
    private func members(_ item: Item) -> [Item] { EbayListing.members(of: item, in: items) }
    private func groupKey(_ item: Item) -> String {
        let m = members(item)
        return m.count > 1 ? (m.map(\.title).min { $0.localizedStandardCompare($1) == .orderedAscending } ?? item.title) : item.title
    }
    private var marked: [Item] { items.filter(\.forSale) }
    private var bundleCandidates: [Item] { marked.filter { $0.ebayListingID == nil && $0.isOwned } }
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
        .onAppear {
            guard let id = SellRouter.shared.focus else { return }
            SellRouter.shared.focus = nil
            selectedID = id
            // Ein einzelner Artikel aus „Verkaufen“: Preise gleich abrufen, wenn sie fehlen oder alt sind.
            if let item = items.first(where: { $0.persistentModelID == id }), !OfferFetcher.stale([item]).isEmpty {
                Task { await compare(item) }
            }
        }
        .sheet(item: $kleinanzeigenItem) { KleinanzeigenSheet(item: $0, suggestedPrice: bestPrice(for: $0)) }
        .sheet(item: $matchesRequest) { MatchesSheet(offer: $0.offer, item: $0.item) }
        .sheet(item: $discogsItem) { DiscogsSellSheet(item: $0, suggestedPrice: discogsPrice) }
        .sheet(item: $listingItem) { ListingSheet(item: $0, suggestedPrice: bestPrice(for: $0)) }
        .sheet(isPresented: $showBuybackList) {
            BuybackListSheet(items: bundleCandidates.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending },
                             refresh: { item in await checkOffers(item) })
        }
        .confirmationDialog("Als verkauft eintragen?", isPresented: Binding(get: { pendingSale != nil }, set: { if !$0 { pendingSale = nil } }), titleVisibility: .visible, presenting: pendingSale) { p in
            Button("Als an \(p.offer.name) verkauft eintragen") { ItemUndo.shared.change(String(localized: "Verkauf"), [p.item]) { p.item.sell(to: p.offer) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { p in
            Text("„\(p.item.title)“ für \(p.offer.price.formatted(.currency(code: "EUR"))) an \(p.offer.name). Der Artikel verlässt das Regal und zählt als Einnahme.")
        }
    }

    // MARK: Liste

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Anzeige", selection: $onlyMarked) {
                Text("Zum Verkauf markiert (\(marked.count))").tag(true)
                Text("Alle Artikel").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden()
            .onChange(of: onlyMarked) { keepVisible = [] }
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
            Button("Markierte als Paket bei eBay verkaufen (\(bundleCandidates.count)) …", systemImage: "shippingbox") {
                SellRouter.shared.bundle = ItemBundle(items: bundleCandidates.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
            }
            .disabled(bundleCandidates.count < 2)
            Button("Ankauf-Liste der markierten …", systemImage: "list.bullet.clipboard") { showBuybackList = true }
                .disabled(bundleCandidates.isEmpty)
        }
        .padding(12)
    }

    private func markBinding(_ item: Item) -> Binding<Bool> {
        Binding(get: { item.forSale }, set: {
            if !$0 { keepVisible.insert(item.uid) } else { keepVisible.remove(item.uid) }
            let on = $0
            ItemUndo.shared.change(String(localized: "Verkaufsmarkierung"), [item]) { item.forSale = on }
        })
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 10) {
            Toggle("Zu verkaufen", isOn: markBinding(item))
                .toggleStyle(.checkbox).labelsHidden()
                .disabled(item.ebayListingID != nil)
            CoverView(item: item).frame(width: 32, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text(item.creator).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if members(item).count > 1 {
                    Label("Im Paket mit \(members(item).count - 1) weiteren", systemImage: "shippingbox.fill")
                        .font(.caption2).foregroundStyle(.green).lineLimit(1)
                }
            }
            Spacer()
            if item.ebayListingID != nil {
                Label(members(item).count > 1 ? String(localized: "eBay-Paket") : "eBay", systemImage: members(item).count > 1 ? "shippingbox.fill" : "cart.fill")
                    .font(.caption.bold()).foregroundStyle(.green)
                    .fixedSize()
            }
            if members(item).count > 1, let p = item.ebayPrice {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(p.formatted(.currency(code: "EUR"))).monospacedDigit().foregroundStyle(.green)
                    Text("Paketpreis").font(.caption2).foregroundStyle(.secondary)
                }
            } else if loading.contains(item.uid) { ProgressView().controlSize(.small) }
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
                        Toggle("Zu verkaufen", isOn: markBinding(item))
                            .disabled(item.ebayListingID != nil)
                            .padding(.top, 4)
                        if let id = item.ebayListingID {
                            Button {
                                if let url = URL(string: "https://www.\(EbayListing.siteDomain)/itm/\(id)") {
                                    WebPreview.shared.open(url, title: "eBay", item: item)
                                }
                            } label: { Label("Bei eBay online – Angebot ansehen", systemImage: "cart.fill") }
                                .foregroundStyle(.green).buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Aktuelle Marktpreise").font(.headline).fixedSize()
                        HStack(spacing: 6) {
                            if loading.contains(item.uid) {
                                ProgressView().controlSize(.small)
                                Text(steps[item.uid] ?? "")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.tail)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 8)
                        .animation(.default, value: steps[item.uid])
                        Button(loading.contains(item.uid) ? String(localized: "Suche läuft …") : String(localized: "Preise abrufen"), systemImage: "magnifyingglass") {
                            Task { await compare(item) }
                        }
                        .disabled(loading.contains(item.uid))
                        .fixedSize()
                    }
                    if !ValueSources.isConfigured {
                        Text("Für Live-Preise trage in den Einstellungen einen eBay-Zugang oder Discogs-Token ein. Die Vergleichslinks unten funktionieren auch ohne.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else if q.isEmpty {
                        Text(quotes[item.uid] == nil ? String(localized: "Noch nicht abgefragt.") : String(localized: "Keine passenden Angebote gefunden."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(q.enumerated()), id: \.offset) { _, e in quoteRow(e) }
                    ForEach(item.priceOffers, id: \.self) { o in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(o.buyback ? String(localized: "\(o.name) Ankauf") : String(localized: "\(o.name) ab"))
                                Text(o.buyback ? String(localized: "Festpreis, sofort") : String(localized: "Richtwert, günstigstes Angebot"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(o.price.formatted(.currency(code: "EUR"))).monospacedDigit().bold()
                            if let ms = o.matches, ms.count > 1 {
                                Button("\(ms.count) Treffer") { matchesRequest = MatchesRequest(offer: o, item: item) }
                            }
                            if let u = URL(string: o.url) {
                                Button("Öffnen") { WebPreview.shared.open(u, title: o.name, item: item) }
                            }
                            if o.buyback {
                                Button("Verkauft …") { pendingSale = PendingSale(item: item, offer: o) }
                            }
                            if o.name == DiscogsPrice.lowName, item.discogsID != nil, item.discogsListingID == nil {
                                Button("Verkaufen") { discogsItem = item; discogsPrice = o.price }
                            }
                        }
                    }
                    if let lid = item.discogsListingID {
                        let st = discogsStates[lid]
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Discogs-Inserat")
                                Text(st == nil ? String(localized: "Wird geprüft …")
                                     : (st!.isDraft ? String(localized: "Entwurf – bei Discogs noch nicht veröffentlicht")
                                        : (st!.isActive ? String(localized: "Online bei Discogs") : st!.status)))
                                    .font(.caption).foregroundStyle(st?.isActive == true ? Color.green : Color.orange)
                            }
                            Spacer()
                            if let p = st?.price { Text(p.formatted(.currency(code: "EUR"))).monospacedDigit().bold() }
                            Button(st?.isDraft == true ? String(localized: "Entwurf online ansehen") : String(localized: "Online ansehen")) {
                                WebPreview.shared.open(DiscogsListing.pageURL(id: lid, draft: st?.isDraft == true), title: "Discogs", item: item)
                            }
                        }
                        .task(id: lid) {
                            if let s = try? await DiscogsListing.status(id: lid) { discogsStates[lid] = s }
                            else { item.discogsListingID = nil }   // bei Discogs nicht mehr vorhanden
                        }
                    }
                    ForEach(PriceProbe.Service.allCases.filter { svc in
                        svc.applies(to: item.kind) && !item.priceOffers.contains { $0.name == svc.name } && PriceProbe.diagnostics[svc] != nil
                    }, id: \.self) { svc in
                        Text("\(svc.name): kein Preis gefunden – \(PriceProbe.diagnostics[svc] ?? "")")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
                    }
                    if !item.priceOffers.isEmpty, !item.priceOffers.contains(where: { $0.name == KleinanzeigenPrice.name }),
                       let d = KleinanzeigenPrice.diagnostics[item.uid] {
                        Text("Kleinanzeigen: kein Preis gefunden – \(d)")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
                    }
                    if let n = momoxNote[item.uid] {
                        Text("momox: \(n)").font(.caption).foregroundStyle(.secondary)
                    }
                    if let at = item.priceOffersAt, !item.priceOffers.isEmpty {
                        Text("Preise von \(at.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(.secondary)
                    }
                    if let best = recommendation(q) {
                        Label(best, systemImage: "star.fill").font(.callout).foregroundStyle(.orange)
                    }
                    if let b = item.bestBuyback {
                        Label(String(localized: "Bester Sofort-Ankauf: \(b.name) – \(b.price.formatted(.currency(code: "EUR")))"), systemImage: "bolt.fill")
                            .font(.callout).foregroundStyle(.green)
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
                Button("Bei Kleinanzeigen einstellen …", systemImage: "megaphone") { kleinanzeigenItem = item }
                    .buttonStyle(.borderedProminent)

                Button("Verkaufstext kopieren", systemImage: "doc.on.doc") {
                    Clipboard.copy(item.saleText)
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
        steps[item.uid] = String(localized: "Frage eBay ab …")
        let q = await EbayValueService.shared.quotes(title: item.title, creator: item.creator,
                                                     barcode: item.barcode, discogsID: item.discogsID)
        quotes[item.uid] = q
        await checkOffers(item)
        if let best = q.max(by: { $0.median < $1.median }) {
            item.valueLow = best.low; item.valueMedian = best.median; item.valueHigh = best.high
            item.valueCount = best.count; item.valueSource = best.source; item.valueUpdatedAt = .now
        }
        loading.remove(item.uid)
        steps[item.uid] = nil
    }

    /// Ankaufs- und Marktplatzpreise abrufen und am Artikel speichern.
    private func checkOffers(_ item: Item) async {
        momoxNote[item.uid] = await OfferFetcher.fetch(item) { steps[item.uid] = $0 }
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
