import SwiftData
import SwiftUI

/// Sammelbearbeitung, wenn mehrere Artikel ausgewählt sind.
struct BulkInspector: View {
    let items: [Item]
    var onDelete: () -> Void
    @Query private var allItems: [Item]
    @State private var confirmUnmark = false
    @State private var tag = ""
    @State private var location = ""
    @State private var series = ""
    @State private var creator = ""
    @State private var publisher = ""
    @State private var seriesMessage: String?

    private var allWishlist: Bool { items.allSatisfy(\.isWishlist) }
    private var allForSale: Bool { items.allSatisfy(\.forSale) }
    private var total: Double { items.compactMap(\.valueMedian).reduce(0, +) }

    var body: some View {
        Form {
            Section {
                Text("\(items.count) Artikel ausgewählt").font(.headline)
                if total > 0 {
                    LabeledContent("Geschätzter Wert", value: total.formatted(.currency(code: "EUR")))
                }
            }

            Section("Ändern") {
                Picker("Typ", selection: Binding<MediaKind?>(
                    get: { Set(items.map(\.kind)).count == 1 ? items.first?.kind : nil },
                    set: { new in if let new { ItemUndo.shared.change(String(localized: "Typ ändern"), items) { items.forEach { $0.kind = new } } } })) {
                    Text("Verschieden").tag(MediaKind?.none)
                    ForEach(MediaKind.allCases) { Text($0.singular).tag(MediaKind?.some($0)) }
                }
                Picker("Zustand", selection: Binding<Condition?>(
                    get: { Set(items.map(\.condition)).count == 1 ? items.first?.condition : nil },
                    set: { new in if let new { ItemUndo.shared.change(String(localized: "Zustand ändern"), items) { items.forEach { $0.condition = new } } } })) {
                    Text("Verschieden").tag(Condition?.none)
                    ForEach(Condition.allCases) { Text($0.label).tag(Condition?.some($0)) }
                }
                Picker("Sprache", selection: Binding<String?>(
                    get: { Set(items.map(\.language)).count == 1 ? items.first?.language : nil },
                    set: { new in
                        guard let new else { return }
                        SafetySnapshot.take(allItems, reason: "Sprache")
                        ItemUndo.shared.change(String(localized: "Sprache ändern"), items) { items.forEach { $0.language = new } }
                    })) {
                    Text("Verschieden").tag(String?.none)
                    Text("Keine Angabe").tag(String?.some(""))
                    Section { ForEach(Languages.frequent) { Text($0.name).tag(String?.some($0.code)) } }
                    Section { ForEach(Languages.all) { Text($0.name).tag(String?.some($0.code)) } }
                }
                HStack {
                    TextField("Autor / Interpret setzen", text: $creator).onSubmit(setCreator)
                    Button("Setzen", action: setCreator).disabled(creator.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack {
                    TextField("Verlag / Label setzen", text: $publisher).onSubmit(setPublisher)
                    Button("Setzen", action: setPublisher).disabled(publisher.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack {
                    TextField("Standort setzen", text: $location).onSubmit(setLocation)
                    Button("Setzen", action: setLocation).disabled(location.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack {
                    TextField("Tag hinzufügen", text: $tag).onSubmit(addTag)
                    Button("Hinzufügen", action: addTag).disabled(tag.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Section("Reihe") {
                HStack {
                    TextField("Reihe setzen", text: $series).onSubmit(setSeries)
                    Button("Setzen", action: setSeries).disabled(series.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Button("Nummern nach Titel vergeben (A–Z)", systemImage: "number") { numberByTitle() }
                    .disabled(items.allSatisfy { $0.series.isEmpty })
                Button("Reihe und Band aus Titeln erkennen", systemImage: "wand.and.stars") {
                    var n = 0
                    ItemUndo.shared.change(String(localized: "Reihe erkennen"), items) { n = SeriesInfo.detect(in: items, overwrite: true) }
                    seriesMessage = n == 0 ? String(localized: "In den Titeln steht kein „Band 3“, „Teil 2“ oder „#4“.") : String(localized: "\(n) Artikel erkannt.")
                }
                if let seriesMessage { Text(seriesMessage).font(.caption).foregroundStyle(.secondary) }
            }

            Section("Lesen und Nutzung") {
                Menu("Status setzen", systemImage: "bookmark") {
                    ForEach(ReadStatus.allCases) { st in
                        Button(st.label(for: .other).replacingOccurrences(of: String(localized: "Offen"), with: String(localized: "Noch offen"))) {
                            ItemUndo.shared.change(String(localized: "Status ändern"), items) { items.forEach { $0.apply(status: st) } }
                        }
                    }
                }
            }

            Section("Status") {
                Button(allWishlist ? String(localized: "In Besitz übernehmen") : String(localized: "Auf die Wunschliste setzen"), systemImage: "heart") {
                    let target = !allWishlist
                    SafetySnapshot.take(allItems, reason: "Wunschliste")
                    ItemUndo.shared.change(String(localized: "Wunschliste ändern"), items) { items.forEach { $0.isWishlist = target } }
                }
                Button(allForSale ? String(localized: "Nicht mehr zum Verkauf") : String(localized: "Als „zu verkaufen“ markieren"), systemImage: "tag") {
                    if allForSale { confirmUnmark = true } else {
                        SafetySnapshot.take(allItems, reason: "Verkauf")
                        ItemUndo.shared.change(String(localized: "Verkaufsmarkierung"), items) { items.forEach { $0.forSale = true } }
                    }
                }
            }

            Section("Daten") {
                Button("Preise aktualisieren", systemImage: "arrow.clockwise") {
                    Task { await WorkTracker.shared.refreshValues(items) }
                }
                .disabled(WorkTracker.shared.isBusy)
                Button("Fehlende Cover und Daten suchen", systemImage: "photo.badge.magnifyingglass") {
                    Task { _ = await WorkTracker.shared.enrich(items) }
                }
                .disabled(WorkTracker.shared.isBusy)
                if WorkTracker.shared.isBusy {
                    Text("Der Fortschritt steht oben über dem Regal.").font(.caption).foregroundStyle(.secondary)
                    Button("Abbrechen") { WorkTracker.shared.cancel() }.buttonStyle(.borderless)
                }
            }

            if items.allSatisfy(\.isOwned) {
                Section {
                    Button("Als Paket verkaufen …", systemImage: "shippingbox") { SellRouter.shared.bundle = ItemBundle(items: items) }
                } footer: {
                    Text("Mehrere Artikel (z. B. eine Buchreihe) als ein Angebot zusammenfassen.")
                }
            }

            Section {
                Button("\(items.count) Artikel entfernen …", systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Markierung bei \(items.count) Artikeln entfernen?", isPresented: $confirmUnmark, titleVisibility: .visible) {
            Button("Nicht mehr zum Verkauf", role: .destructive) {
                SafetySnapshot.take(allItems, reason: "Verkauf")
                ItemUndo.shared.change(String(localized: "Verkaufsmarkierung"), items) { items.forEach { $0.forSale = false } }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Vorher legt Regal automatisch einen Sicherungspunkt an. Unter Einstellungen › Sicherungspunkte holst du die Markierungen zurück.")
        }
    }

    private func addTag() {
        let t = tag.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        for item in items where !item.tags.contains(t) { item.tagsRaw = (item.tags + [t]).joined(separator: ", ") }
        tag = ""
    }

    private func setCreator() {
        let name = creator.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        SafetySnapshot.take(allItems, reason: "Autor")
        items.forEach { $0.creator = name }
        creator = ""
    }

    private func setPublisher() {
        let name = publisher.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        SafetySnapshot.take(allItems, reason: "Verlag")
        items.forEach { $0.publisher = name }
        publisher = ""
    }

    private func setSeries() {
        let name = series.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        items.forEach { $0.series = name }
        series = ""
    }

    /// Hilfreich, wenn Bände keine Nummer im Titel tragen: in der Reihenfolge der Titel 1, 2, 3 …
    private func numberByTitle() {
        let sorted = items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        for (i, item) in sorted.enumerated() { item.seriesNumber = Double(i + 1) }
        seriesMessage = String(localized: "Bände 1 bis \(sorted.count) vergeben.")
    }

    private func setLocation() {
        let l = location.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty else { return }
        items.forEach { $0.location = l }
        location = ""
    }
}
