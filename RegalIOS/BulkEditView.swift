import SwiftData
import SwiftUI

/// Sammelbearbeitung für mehrere ausgewählte Artikel.
struct IOSBulkSheet: View {
    @Query private var allItems: [Item]
    let items: [Item]
    var onDone: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var tag = ""
    @State private var location = ""
    @State private var series = ""
    @State private var message: String?
    @State private var working = false
    @State private var confirmDelete = false

    private var allWishlist: Bool { items.allSatisfy(\.isWishlist) }
    private var allForSale: Bool { items.allSatisfy(\.forSale) }
    private var total: Double { items.compactMap(\.valueMedian).reduce(0, +) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(items.count) Artikel ausgewählt").font(.headline)
                    if total > 0 { LabeledContent("Geschätzter Wert", value: total.formatted(.currency(code: "EUR"))) }
                }

                Section("Ändern") {
                    Picker("Typ", selection: Binding<MediaKind?>(
                        get: { Set(items.map(\.kind)).count == 1 ? items.first?.kind : nil },
                        set: { new in if let new { items.forEach { $0.kind = new } } })) {
                        Text("Verschieden").tag(MediaKind?.none)
                        ForEach(MediaKind.allCases) { Text($0.singular).tag(MediaKind?.some($0)) }
                    }
                    Picker("Zustand", selection: Binding<Condition?>(
                        get: { Set(items.map(\.condition)).count == 1 ? items.first?.condition : nil },
                        set: { new in if let new { items.forEach { $0.condition = new } } })) {
                        Text("Verschieden").tag(Condition?.none)
                        ForEach(Condition.allCases) { Text($0.label).tag(Condition?.some($0)) }
                    }
                    HStack {
                        TextField("Standort setzen", text: $location).onSubmit(setLocation)
                        Button("Setzen", action: setLocation).disabled(location.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    HStack {
                        TextField("Tag hinzufügen", text: $tag).onSubmit(addTag)
                            .textInputAutocapitalization(.never)
                        Button("Hinzufügen", action: addTag).disabled(tag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .buttonStyle(.borderless)

                Section("Reihe") {
                    HStack {
                        TextField("Reihe setzen", text: $series).onSubmit(setSeries)
                        Button("Setzen", action: setSeries).disabled(series.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .buttonStyle(.borderless)
                    Button("Nummern nach Titel vergeben (A–Z)", systemImage: "number") { numberByTitle() }
                        .disabled(items.allSatisfy { $0.series.isEmpty })
                    Button("Reihe und Band aus Titeln erkennen", systemImage: "wand.and.stars") {
                        let n = SeriesInfo.detect(in: items, overwrite: true)
                        message = n == 0 ? String(localized: "In den Titeln steht kein „Band 3“, „Teil 2“ oder „#4“.") : String(localized: "\(n) Artikel erkannt.")
                    }
                }

                Section("Lesen und Nutzung") {
                    Menu("Status setzen", systemImage: "bookmark") {
                        ForEach(ReadStatus.allCases) { st in
                            Button(st.label(for: .other).replacingOccurrences(of: String(localized: "Offen"), with: String(localized: "Noch offen"))) {
                                items.forEach { $0.apply(status: st) }
                            }
                        }
                    }
                }

                Section("Status") {
                    Button(allWishlist ? String(localized: "In Besitz übernehmen") : String(localized: "Auf die Wunschliste setzen"), systemImage: "heart") {
                        let target = !allWishlist
                        SafetySnapshot.take(allItems, reason: "Wunschliste")
                        items.forEach { $0.isWishlist = target }
                    }
                    Button(allForSale ? String(localized: "Nicht mehr zum Verkauf") : String(localized: "Als „zu verkaufen“ markieren"), systemImage: "tag") {
                        let target = !allForSale
                        SafetySnapshot.take(allItems, reason: "Verkauf")
                        items.forEach { $0.forSale = target }
                    }
                }

                Section("Daten") {
                    Button("Preise aktualisieren", systemImage: "arrow.clockwise") { refreshValues() }.disabled(working)
                    Button("Fehlende Cover und Daten suchen", systemImage: "photo.badge.magnifyingglass") { enrich() }.disabled(working)
                    if working { HStack { ProgressView(); Text(message ?? "").font(.caption).foregroundStyle(.secondary) } }
                }

                if let message, !working { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }

                Section {
                    Button("\(items.count) Artikel entfernen …", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Auswahl bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .confirmationDialog(items.allSatisfy(\.isTrashed) ? String(localized: "\(items.count) Artikel endgültig löschen?") : String(localized: "\(items.count) Artikel in den Papierkorb legen?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Bestätigen", role: .destructive) {
                    items.forEach { $0.isTrashed ? context.delete($0) : $0.moveToTrash() }
                    onDone()
                    dismiss()
                }
            }
        }
    }

    private func addTag() {
        let t = tag.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        for item in items where !item.tags.contains(t) { item.tagsRaw = (item.tags + [t]).joined(separator: ", ") }
        tag = ""
    }

    private func setSeries() {
        let name = series.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        items.forEach { $0.series = name }
        series = ""
    }

    private func numberByTitle() {
        let sorted = items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        for (i, item) in sorted.enumerated() { item.seriesNumber = Double(i + 1) }
        message = String(localized: "Bände 1 bis \(sorted.count) vergeben.")
    }

    private func setLocation() {
        let l = location.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty else { return }
        items.forEach { $0.location = l }
        location = ""
    }

    private func refreshValues() {
        working = true
        Task {
            for (i, item) in items.enumerated() {
                message = String(localized: "Preise: \(i + 1) von \(items.count)")
                _ = await item.refreshValue()
                try? await Task.sleep(for: .milliseconds(600))
            }
            working = false
            message = String(localized: "Preise aktualisiert.")
        }
    }

    private func enrich() {
        working = true
        message = String(localized: "Suche …")
        Task {
            let n = await Enrichment.run(items) { done, total, title in
                Task { @MainActor in message = "\(done)/\(total) · \(title)" }
            }
            working = false
            message = String(localized: "\(n) Artikel ergänzt.")
        }
    }
}
