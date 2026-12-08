import AppKit
import SwiftData
import SwiftUI

/// Verkaufs-Assistent: bereitet das Inserat vor, kopiert es für jede Plattform und stellt bei Discogs und eBay direkt ein.
struct ListingSheet: View {
    @Bindable var item: Item
    let suggestedPrice: Double?
    var bundle: [Item] = []
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ListingDraft
    @State private var priceField: String
    @State private var flaws: Set<String> = []
    @State private var flawNote = ""
    @State private var web: WebPreview.Request?
    @State private var busy = false
    @State private var status: String?
    @State private var error: String?
    @State private var confirmEbay = false
    @State private var confirmDiscogs = false
    @State private var asDraft = true
    @AppStorage("ebayPostalCode") private var postalCode = ""
    @AppStorage(ListingMemory.languageKey) private var language = "Deutsch"

    private var isBundle: Bool { bundle.count > 1 }
    private var group: [Item] { isBundle ? bundle : [item] }
    @State private var confirmEnd = false

    init(item: Item, suggestedPrice: Double?, bundle: [Item] = []) {
        self.item = item
        self.suggestedPrice = suggestedPrice
        self.bundle = bundle
        let d = bundle.count > 1 ? ListingBuilder.bundleDraft(for: bundle, price: suggestedPrice) : ListingBuilder.draft(for: item, price: suggestedPrice)
        _draft = State(initialValue: d)
        _flaws = State(initialValue: ListingMemory.initialFlaws(for: item))
        _flawNote = State(initialValue: item.saleNote)
        _priceField = State(initialValue: d.price > 0 ? String(format: "%.2f", d.price).replacingOccurrences(of: ".", with: ",") : "")
    }

    private var price: Double { Double(priceField.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var current: ListingDraft {
        var d = draft
        d.price = price
        let list = ListingBuilder.flawOptions(for: item.kind).filter { flaws.contains($0) }
        var parts = list.map { String(localized: String.LocalizationValue($0)) + "." }
        let note = flawNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { parts.append(note) }
        d.details = parts.isEmpty ? "" : String(localized: "Zustand im Detail: ") + parts.joined(separator: " ")
        return d
    }
    /// Mindestens ein echter Mangel angekreuzt (nicht nur „rauchfrei“ oder „getestet“).
    private var hasFlaws: Bool {
        flaws.contains { !$0.hasPrefix("Aus ") && !$0.contains("getestet") && !$0.contains("einwandfrei") }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CoverView(item: item).frame(width: 40, height: 56)
                VStack(alignment: .leading) {
                    Text(isBundle ? String(localized: "Paket vorbereiten (\(bundle.count) Artikel)") : String(localized: "Inserat vorbereiten")).font(.headline)
                    Text(isBundle ? draft.title : item.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()
            Form {
                Section("Inserat") {
                    TextField("Titel", text: $draft.title)
                    TextField("Preis in €", text: $priceField)
                    Picker("Zustand", selection: $draft.condition) {
                        ForEach(Condition.allCases.filter { $0 != .unknown }) { Text($0.label).tag($0) }
                    }
                    TextEditor(text: $draft.description).frame(minHeight: 110).font(.body)
                }

                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(ListingBuilder.flawOptions(for: item.kind), id: \.self) { f in
                            Toggle(LocalizedStringKey(f), isOn: Binding(get: { flaws.contains(f) },
                                                    set: { if $0 { flaws.insert(f) } else { flaws.remove(f) } }))
                                .toggleStyle(.checkbox)
                        }
                    }
                    TextField("Weitere Hinweise oder Mängel", text: $flawNote, axis: .vertical)
                        .lineLimit(1...3)
                    if hasFlaws && (draft.condition == .sealed || draft.condition == .mint) {
                        Label("Du hast Mängel angegeben, der Zustand steht aber auf „\(draft.condition.label)“. Bitte prüfen.",
                              systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                    }
                    if !current.details.isEmpty {
                        Text(current.details).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Zustand im Detail")
                } footer: {
                    Text("Ehrliche Angaben vermeiden Rückfragen und Rückgaben. Die Auswahl wird unten an die Beschreibung angehängt.")
                }

                Section("Kopieren") {
                    HStack {
                        Button("Alles kopieren", systemImage: "doc.on.doc") { ListingBuilder.copy(current.clipboardText) }
                        Button("Titel") { ListingBuilder.copy(draft.title) }
                        Button("Beschreibung") { ListingBuilder.copy(current.fullDescription) }
                        Button("Preis") { ListingBuilder.copy(current.priceText) }
                    }
                    HStack {
                        Button("Cover kopieren", systemImage: "photo.on.rectangle") { copyCover() }
                            .disabled(item.coverData == nil)
                        Button("Cover als Datei sichern …", systemImage: "square.and.arrow.down") { saveCover() }
                            .disabled(item.coverData == nil)
                    }
                }

                Section {
                    ForEach(targets, id: \.name) { t in
                        Button { open(t) } label: {
                            HStack {
                                Label(t.name, systemImage: t.symbol)
                                Spacer()
                                Text(t.hint).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Seite öffnen")
                } footer: {
                    Text("Der fertige Text liegt dabei schon in der Zwischenablage: auf der Seite nur noch einfügen (⌘V). Bei rebuy und momox liegt der Strichcode in der Zwischenablage.")
                }

                Section("Direkt aus Regal einstellen") {
                    if !isBundle { discogsRow }
                    ebayRow
                    if let status { HStack { if busy { ProgressView().controlSize(.small) }; Text(status).font(.callout) } }
                    if let error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 640, height: 720)
        .sheet(item: $web) { WebPreviewSheet(request: $0) }
        .onChange(of: flaws) { _, f in if !isBundle { item.saleFlawsRaw = f.sorted().joined(separator: "|") }; ListingMemory.remember(f) }
        .onChange(of: flawNote) { _, n in if !isBundle { item.saleNote = n } }
        .onChange(of: draft.condition) { old, new in
            draft.description = ListingBuilder.updateCondition(in: draft.description, from: old, to: new)
        }
        .confirmationDialog("Bei eBay veröffentlichen?", isPresented: $confirmEbay) {
            Button("Jetzt bei eBay einstellen") { Task { await listOnEbay() } }
        } message: {
            Text("Das Angebot geht sofort live (\(current.priceText) €). eBay kann Gebühren berechnen.")
        }
        .confirmationDialog("Angebot bei eBay beenden?", isPresented: $confirmEnd) {
            Button("Angebot beenden", role: .destructive) { Task { await endOnEbay() } }
        } message: {
            Text("Das Angebot wird bei eBay sofort beendet. Die Artikel bleiben in Regal.")
        }
        .confirmationDialog("Bei Discogs einstellen?", isPresented: $confirmDiscogs) {
            Button("Jetzt veröffentlichen") { Task { await listOnDiscogs(publish: true) } }
        } message: {
            Text("Der Eintrag ist sofort im Marktplatz sichtbar.")
        }
    }

    // MARK: Zielseiten

    private struct Target { let name: String; let symbol: String; let hint: String; let url: URL; let copyBarcode: Bool }

    private var targets: [Target] {
        var t: [Target] = []
        func add(_ n: String, _ s: String, _ h: String, _ u: String, barcode: Bool = false) {
            if let url = URL(string: u) { t.append(Target(name: n, symbol: s, hint: h, url: url, copyBarcode: barcode)) }
        }
        add(String(localized: "Kleinanzeigen"), "megaphone", String(localized: "Anzeige aufgeben"), "https://www.kleinanzeigen.de/p-anzeige-aufgeben.html")
        add("eBay", "cart", String(localized: "Verkaufen"), "https://www.\(EbayListing.siteDomain)/sl/prelist/suggest")
        if !isBundle, let id = item.discogsID { add("Discogs", "opticaldisc", String(localized: "Eintrag erstellen"), "https://www.discogs.com/sell/post/\(id)") }
        if !isBundle, item.kind == .book { add("Booklooker", "books.vertical", String(localized: "Anmelden und einstellen"), "https://www.booklooker.de/") }
        if !isBundle, [.book, .cd, .lp, .dvd, .bluray, .game].contains(item.kind) {
            add("rebuy", "shippingbox", String(localized: "Ankauf, Strichcode"), "https://www.rebuy.de/verkaufen", barcode: true)
            add("momox", "shippingbox", String(localized: "Ankauf, Strichcode"), "https://www.momox.de/verkaufen/", barcode: true)
        }
        return t
    }

    private func open(_ t: Target) {
        if t.copyBarcode, !item.barcode.isEmpty { ListingBuilder.copy(item.barcode) } else { ListingBuilder.copy(current.clipboardText) }
        web = WebPreview.Request(url: t.url, title: t.name, item: item)
    }

    // MARK: Cover

    private func copyCover() {
        guard let d = item.coverData, let img = NSImage(data: d) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
    }

    private func saveCover() {
        guard let d = item.coverData else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(item.title).jpg"
        panel.allowedContentTypes = [.jpeg]
        if panel.runModal() == .OK, let url = panel.url { try? d.write(to: url) }
    }

    // MARK: Discogs

    @ViewBuilder private var discogsRow: some View {
        if item.discogsID != nil {
            if let listing = item.discogsListingID {
                HStack {
                    Label("Bei Discogs eingetragen", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button("Ansehen") {
                        Task {
                            let draft = (try? await DiscogsListing.status(id: listing))??.isDraft == true
                            web = WebPreview.Request(url: DiscogsListing.pageURL(id: listing, draft: draft), title: "Discogs")
                        }
                    }
                }
            } else if DiscogsListing.isConfigured {
                Toggle("Zuerst als Entwurf anlegen (empfohlen)", isOn: $asDraft)
                Button("Bei Discogs einstellen", systemImage: "opticaldisc") {
                    if asDraft { Task { await listOnDiscogs(publish: false) } } else { confirmDiscogs = true }
                }
                .disabled(busy || price <= 0)
            } else {
                Text("Discogs: Token in den Einstellungen eintragen.").font(.callout).foregroundStyle(.secondary)
            }
        } else if item.kind == .lp || item.kind == .cd {
            Text("Discogs: Dieser Artikel hat noch keine Discogs-Nummer (über „Fehlende Daten suchen“ oder eine erneute Suche per Strichcode).")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func listOnDiscogs(publish: Bool) async {
        guard let id = item.discogsID else { return }
        busy = true; error = nil; status = String(localized: "Discogs: Eintrag wird angelegt …")
        defer { busy = false }
        do {
            let r = try await DiscogsListing.create(releaseID: id, draft: current, publish: publish)
            item.discogsListingID = r.id
            item.forSale = true
            status = publish ? String(localized: "Bei Discogs veröffentlicht.") : String(localized: "Entwurf bei Discogs angelegt. Prüfe ihn dort und veröffentliche ihn.")
            web = WebPreview.Request(url: r.url, title: "Discogs")
        } catch {
            status = nil; self.error = error.localizedDescription
        }
    }

    // MARK: eBay

    @ViewBuilder private var ebayRow: some View {
        if !EbayListing.isConfigured {
            Text("eBay: Client-ID, Secret und RuName in den Einstellungen eintragen (siehe Hilfe › eBay-Verkauf einrichten).")
                .font(.callout).foregroundStyle(.secondary)
        } else if !EbayListing.isConnected {
            Button("Mit eBay verbinden", systemImage: "link") { connectEbay() }
            Text("Einmalige Anmeldung bei eBay, damit Regal in deinem Namen Angebote anlegen darf.").font(.caption).foregroundStyle(.secondary)
        } else if let id = item.ebayListingID {
            HStack {
                Label("Bei eBay eingestellt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                Button("Ansehen") {
                    web = WebPreview.Request(url: URL(string: "https://www.\(EbayListing.siteDomain)/itm/\(id)")!, title: "eBay")
                }
                Button("Beenden …", role: .destructive) { confirmEnd = true }
            }
        } else {
            TextField("Postleitzahl", text: $postalCode, prompt: Text("z. B. 01067"))
            Picker("Sprache", selection: $language) {
                ForEach(ListingMemory.languages, id: \.self) { Text(LocalizedStringKey($0)).tag($0) }
            }
            Text("Von hier aus verschickst du. eBay verlangt sie einmalig als Standort; Regal merkt sie sich.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Bei eBay einstellen", systemImage: "cart") { confirmEbay = true }
                .disabled(busy || price <= 0 || postalCode.trimmingCharacters(in: .whitespaces).isEmpty)
            if price <= 0 { Text("Trag oben einen Preis ein, dann wird der Knopf aktiv.").font(.caption).foregroundStyle(.orange) }
            Button("eBay-Verbindung trennen") { EbayListing.disconnect(); status = String(localized: "Getrennt."); error = nil }
                .buttonStyle(.link).font(.caption)
        }
    }

    private func connectEbay() {
        guard let url = EbayListing.consentURL else { return }
        error = nil
        var req = WebPreview.Request(url: url, title: String(localized: "eBay-Anmeldung"))
        req.interceptor = { visited in
            guard let code = EbayListing.authCode(from: visited) else { return false }
            Task {
                do {
                    try await EbayListing.shared.connect(code: code)
                    status = String(localized: "Mit eBay verbunden.")
                } catch { self.error = error.localizedDescription }
            }
            return true
        }
        web = req
    }

    private func endOnEbay() async {
        busy = true; error = nil; status = String(localized: "eBay: Angebot wird beendet …")
        defer { busy = false }
        do {
            let all = item.modelContext.flatMap { try? $0.fetch(FetchDescriptor<Item>()) } ?? [item]
            let members = EbayListing.members(of: item, in: all)
            let wasActive = try await EbayListing.shared.end(group: members)
            for i in members { i.ebayListingID = nil; i.ebayStatus = ""; i.ebayViews = nil; i.ebayWatchers = nil; i.ebayPrice = nil; i.ebayCheckedAt = nil }
            status = wasActive ? String(localized: "Angebot bei eBay beendet.") : String(localized: "Das Angebot war bei eBay schon beendet und wurde aus Regal entfernt.")
        } catch {
            status = nil; self.error = error.localizedDescription
        }
    }

    private func listOnEbay() async {
        busy = true; error = nil; status = String(localized: "eBay: Vorbereitung …")
        defer { busy = false }
        do {
            let r = try await EbayListing.shared.publish(item: item, draft: current, imageData: item.coverData, language: language, bundle: isBundle ? bundle : [],
                                                         postalCode: postalCode) { status = String(localized: "eBay: \($0)") }
            for i in group { i.ebayListingID = r.listingID; i.forSale = true; i.ebayPrice = current.price }
            status = String(localized: "Bei eBay veröffentlicht.")
            web = WebPreview.Request(url: r.url, title: "eBay")
        } catch {
            status = nil; self.error = error.localizedDescription
        }
    }
}
