import Observation
import SwiftUI

/// Bestandsabgleich mit Vorschau: Regal fragt den gewählten Anbieter ab, zeigt alle Unterschiede
/// (Ergänzungen und abweichende Werte), und du wählst aus, was übernommen wird.
@MainActor @Observable
final class CatalogPreviewModel {
    enum Field: CaseIterable {
        case creator, publisher, language, genre, summary, year, pageCount

        var label: String {
            switch self {
            case .creator: String(localized: "Autor / Interpret")
            case .publisher: String(localized: "Verlag / Label")
            case .language: String(localized: "Sprache")
            case .genre: String(localized: "Genre")
            case .summary: String(localized: "Beschreibung")
            case .year: String(localized: "Jahr")
            case .pageCount: String(localized: "Seiten")
            }
        }
        func value(of i: Item) -> String {
            switch self {
            case .creator: i.creator
            case .publisher: i.publisher
            case .language: Languages.name(i.language)
            case .genre: i.genre
            case .summary: i.summary
            case .year: i.year.map(String.init) ?? ""
            case .pageCount: i.pageCount.map(String.init) ?? ""
            }
        }
        func value(of d: ItemDraft) -> String {
            switch self {
            case .creator: d.creator
            case .publisher: d.publisher
            case .language: Languages.name(d.language)
            case .genre: d.genre
            case .summary: d.summary
            case .year: d.year.map(String.init) ?? ""
            case .pageCount: d.pageCount.map(String.init) ?? ""
            }
        }
        func set(_ v: String, on i: Item) {
            switch self {
            case .creator: i.creator = v
            case .publisher: i.publisher = v
            case .language: i.language = Languages.normalize(v)
            case .genre: i.genre = v
            case .summary: i.summary = v
            case .year: i.year = Int(v)
            case .pageCount: i.pageCount = Int(v)
            }
        }
    }

    struct Row: Identifiable {
        let id = UUID()
        let item: Item
        let field: Field
        let old: String
        let new: String
        var isFill: Bool { old.isEmpty }
        var selected: Bool
    }

    var rows: [Row] = []
    var running = true
    var done = 0
    var total = 0
    var current = ""
    var notFound = 0
    var stopRequested = false

    func run(_ items: [Item], provider: CatalogProvider) async {
        let todo = items.filter { !$0.barcode.isEmpty && provider.kinds.contains($0.kind) }
        total = todo.count
        let lookup = LookupService()
        for item in todo {
            if stopRequested || Task.isCancelled { break }
            current = [item.title, item.creator].filter { !$0.isEmpty }.joined(separator: " – ")
            if let d = await lookup.draft(code: item.barcode, kind: item.kind, provider: provider) {
                for f in Field.allCases {
                    let new = f.value(of: d), old = f.value(of: item)
                    guard !new.isEmpty, new != old else { continue }
                    // Ergänzungen sind vorgewählt, Ersetzungen nicht.
                    rows.append(Row(item: item, field: f, old: old, new: new, selected: old.isEmpty))
                }
            } else {
                notFound += 1
            }
            done += 1
            try? await Task.sleep(for: .milliseconds(700))
        }
        running = false
    }

    func apply(allItems: [Item]) -> Int {
        let chosen = rows.filter(\.selected)
        if chosen.contains(where: { !$0.isFill }) { SafetySnapshot.take(allItems, reason: "Abgleich") }
        for r in chosen { r.field.set(r.new, on: r.item) }
        return chosen.count
    }
}

struct CatalogPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let provider: CatalogProvider
    let items: [Item]
    let allItems: [Item]
    var onApplied: (Int) -> Void = { _ in }

    @State private var model = CatalogPreviewModel()
    @State private var filter = Filter.all

    private enum Filter: String, CaseIterable, Identifiable {
        case all, fills, changes
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: String(localized: "Alle")
            case .fills: String(localized: "Ergänzungen")
            case .changes: String(localized: "Änderungen")
            }
        }
    }

    private var visible: [Int] {
        model.rows.indices.filter {
            switch filter {
            case .all: true
            case .fills: model.rows[$0].isFill
            case .changes: !model.rows[$0].isFill
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vorschau: \(provider.name)").font(.headline)
                    Text(model.running
                         ? String(localized: "Frage ab … \(model.done) von \(model.total)")
                         : String(localized: "\(model.rows.count) Unterschiede bei \(Set(model.rows.map { $0.item.uid }).count) Artikeln, \(model.notFound) nicht gefunden."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.running {
                    ProgressView().controlSize(.small)
                    Button("Anhalten") { model.stopRequested = true }
                }
            }
            .padding()
            if model.running {
                ProgressView(value: Double(model.done), total: Double(max(1, model.total)))
                    .padding(.horizontal)
                Text(model.current).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.horizontal).padding(.top, 4)
            }
            Divider().padding(.top, 8)

            if model.rows.isEmpty {
                ContentUnavailableView(model.running ? String(localized: "Suche läuft …") : String(localized: "Keine Unterschiede"),
                                       systemImage: model.running ? "magnifyingglass" : "checkmark.circle")
                    .frame(maxHeight: .infinity)
            } else {
                HStack {
                    Picker("Anzeige", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
                    Spacer()
                    Button("Alle auswählen") { for i in visible { model.rows[i].selected = true } }
                    Button("Keine") { for i in visible { model.rows[i].selected = false } }
                }
                .padding(.horizontal).padding(.vertical, 8)
                List {
                    ForEach(visible, id: \.self) { i in
                        HStack(alignment: .top) {
                            Toggle("", isOn: $model.rows[i].selected).labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.rows[i].item.title).font(.callout.weight(.medium)).lineLimit(1)
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(model.rows[i].field.label).font(.caption).foregroundStyle(.secondary)
                                    if !model.rows[i].old.isEmpty {
                                        Text(model.rows[i].old).font(.caption).foregroundStyle(.secondary)
                                            .strikethrough().lineLimit(2)
                                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Text(model.rows[i].new).font(.caption).foregroundStyle(model.rows[i].isFill ? Color.green : Color.orange)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }

            Divider()
            HStack {
                Text("Ergänzungen sind vorgewählt, Änderungen musst du selbst auswählen. Vor Änderungen legt Regal einen Sicherungspunkt an.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Schließen", role: .cancel) { model.stopRequested = true; dismiss() }.keyboardShortcut(.cancelAction)
                Button("Übernehmen (\(model.rows.filter(\.selected).count))") {
                    model.stopRequested = true
                    onApplied(model.apply(allItems: allItems))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.rows.allSatisfy { !$0.selected })
            }
            .padding()
        }
        .frame(width: 700, height: 560)
        .task { await model.run(items, provider: provider) }
    }
}
