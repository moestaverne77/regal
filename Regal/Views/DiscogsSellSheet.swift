import SwiftUI

/// Angaben, die Discogs für ein Inserat verlangt: Zustand von Platte und Hülle, Preis, Beschreibung, Standort, Gewicht.
struct DiscogsSellSheet: View {
    @Bindable var item: Item
    let suggestedPrice: Double
    @Environment(\.dismiss) private var dismiss
    @AppStorage("discogsLocation") private var location = ""
    @AppStorage("discogsAllowOffers") private var allowOffers = false
    @AppStorage("discogsWeight") private var weightText = "230"
    @State private var media: String
    @State private var sleeve: String
    @State private var priceField: String
    @State private var comments: String
    @State private var publish = false
    @State private var busy = false
    @State private var error: String?
    @State private var done: DiscogsListing.Created?
    @State private var web: WebPreview.Request?

    init(item: Item, suggestedPrice: Double) {
        self.item = item
        self.suggestedPrice = suggestedPrice
        let d = ListingBuilder.draft(for: item, price: suggestedPrice)
        let c = DiscogsListing.condition(d.condition)
        _media = State(initialValue: c)
        _sleeve = State(initialValue: c)
        _priceField = State(initialValue: String(format: "%.2f", suggestedPrice).replacingOccurrences(of: ".", with: ","))
        _comments = State(initialValue: d.fullDescription)
    }

    private var price: Double { Double(priceField.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CoverView(item: item).frame(width: 40, height: 56)
                VStack(alignment: .leading) {
                    Text(item.title).font(.headline)
                    Text("Bei Discogs verkaufen").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            Form {
                Section("Zustand") {
                    Picker("Platte / Medium", selection: $media) { ForEach(DiscogsListing.mediaGrades, id: \.self) { Text($0).tag($0) } }
                    Picker("Hülle", selection: $sleeve) { ForEach(DiscogsListing.sleeveGrades, id: \.self) { Text($0).tag($0) } }
                }
                Section("Angebot") {
                    TextField("Preis (€)", text: $priceField)
                    Toggle("Preisvorschläge erlauben", isOn: $allowOffers)
                    TextField("Gewicht (Gramm)", text: $weightText, prompt: Text("z. B. 230 für eine LP"))
                    TextField("Standort", text: $location, prompt: Text("z. B. Dresden, Deutschland"))
                }
                Section("Beschreibung") {
                    TextEditor(text: $comments).frame(minHeight: 110).font(.body)
                }
                Section {
                    Picker("Veröffentlichung", selection: $publish) {
                        Text("Als Entwurf anlegen").tag(false)
                        Text("Sofort veröffentlichen").tag(true)
                    }
                    .pickerStyle(.radioGroup)
                } footer: {
                    Text("Entwürfe findest du bei Discogs unter Verkaufen › Inventar verwalten. Discogs erhebt eine Verkaufsgebühr. Eigene Fotos kannst du nur auf der Discogs-Webseite hinzufügen.")
                }
                if let error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
                if let done {
                    HStack {
                        Label(publish ? "Bei Discogs veröffentlicht." : "Entwurf bei Discogs angelegt.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Spacer()
                        Button("Ansehen") { web = WebPreview.Request(url: DiscogsListing.pageURL(id: done.id, draft: !publish), title: "Discogs") }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(done == nil ? "Abbrechen" : "Fertig") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(publish ? "Veröffentlichen" : "Entwurf anlegen") { Task { await send() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || price <= 0 || done != nil || item.discogsID == nil)
            }
            .padding()
        }
        .frame(width: 540, height: 720)
        .sheet(item: $web) { WebPreviewSheet(request: $0) }
    }

    @MainActor private func send() async {
        guard let id = item.discogsID else { return }
        busy = true; error = nil; defer { busy = false }
        var d = ListingBuilder.draft(for: item, price: price)
        d.price = price
        var x = DiscogsListing.Extras()
        x.media = media; x.sleeve = sleeve; x.allowOffers = allowOffers
        x.location = location.trimmingCharacters(in: .whitespaces)
        x.weight = Int(weightText.trimmingCharacters(in: .whitespaces))
        x.comments = comments
        do {
            let r = try await DiscogsListing.create(releaseID: id, draft: d, publish: publish, extras: x)
            item.discogsListingID = r.id
            item.forSale = true
            done = r
        } catch { self.error = error.localizedDescription }
    }
}
