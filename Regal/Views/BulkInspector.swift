import SwiftUI

/// Sammelbearbeitung, wenn mehrere Artikel ausgewählt sind.
struct BulkInspector: View {
    let items: [Item]
    var onDelete: () -> Void
    @State private var tag = ""
    @State private var location = ""
    @State private var working = false
    @State private var progress: WorkProgress?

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
                    Button("Hinzufügen", action: addTag).disabled(tag.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Section("Status") {
                Button(allWishlist ? "In Besitz übernehmen" : "Auf die Wunschliste setzen", systemImage: "heart") {
                    let target = !allWishlist
                    items.forEach { $0.isWishlist = target }
                }
                Button(allForSale ? "Nicht mehr zum Verkauf" : "Als „zu verkaufen“ markieren", systemImage: "tag") {
                    let target = !allForSale
                    items.forEach { $0.forSale = target }
                }
            }

            Section("Daten") {
                Button("Preise aktualisieren", systemImage: "arrow.clockwise") {
                    Task {
                        working = true
                        progress = WorkProgress(title: "Preise:", total: items.count)
                        for item in items {
                            if progress?.cancelled == true { break }
                            _ = await item.refreshValue()
                            progress?.done += 1
                        }
                        progress = nil
                        working = false
                    }
                }
                .disabled(working)
                Button("Fehlende Cover und Daten suchen", systemImage: "photo.badge.magnifyingglass") {
                    Task {
                        working = true
                        _ = await Enrichment.run(items) { _, _ in }
                        working = false
                    }
                }
                .disabled(working)
                if let progress {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: progress.fraction)
                        Text("\(progress.done) von \(progress.total)" + (progress.remainingText.map { " · \($0)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        Button("Abbrechen") { self.progress?.cancelled = true }.buttonStyle(.borderless).font(.caption)
                    }
                } else if working { ProgressView().controlSize(.small) }
            }

            Section {
                Button("\(items.count) Artikel entfernen …", systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
    }

    private func addTag() {
        let t = tag.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        for item in items where !item.tags.contains(t) { item.tagsRaw = (item.tags + [t]).joined(separator: ", ") }
        tag = ""
    }

    private func setLocation() {
        let l = location.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty else { return }
        items.forEach { $0.location = l }
        location = ""
    }
}
