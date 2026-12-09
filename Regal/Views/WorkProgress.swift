import Observation
import SwiftUI

/// Fortschritt einer längeren Abfrage (z. B. Preise für viele Artikel).
struct WorkProgress: Equatable {
    var title: String
    var done = 0
    var total: Int
    var current = ""          // Artikel, der gerade abgefragt wird
    var source = ""           // Quelle der laufenden Abfrage
    var failed = 0
    var added = 0             // Artikel, die erstmals einen Preis bekamen
    var updated = 0           // Artikel, deren Preis sich geändert hat
    var unchanged = 0
    var start = Date.now
    var cancelled = false
    /// Ergebnis je Artikel, für die Detailansicht.
    var log: [Entry] = []

    enum Outcome: String, CaseIterable, Identifiable {
        case added, updated, unchanged, failed
        var id: String { rawValue }
        var label: String {
            switch self {
            case .added: String(localized: "Neu")
            case .updated: String(localized: "Aktualisiert")
            case .unchanged: String(localized: "Unverändert")
            case .failed: String(localized: "Ohne Ergebnis")
            }
        }
        var symbol: String {
            switch self {
            case .added: "plus.circle.fill"
            case .updated: "arrow.triangle.2.circlepath.circle.fill"
            case .unchanged: "equal.circle"
            case .failed: "exclamationmark.circle.fill"
            }
        }
        var color: Color {
            switch self {
            case .added: .green
            case .updated: .blue
            case .unchanged: .secondary
            case .failed: .orange
            }
        }
    }

    struct Entry: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let outcome: Outcome
        var detail = ""
    }
    func count(_ o: Outcome) -> Int { log.filter { $0.outcome == o }.count }

    var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    var elapsed: TimeInterval { Date.now.timeIntervalSince(start) }

    /// Geschätzte Restzeit, erst nach ein paar Schritten verlässlich.
    var remaining: TimeInterval? {
        guard done >= 2, done < total else { return nil }
        return elapsed / Double(done) * Double(total - done)
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Zentrale Stelle für Massenabfragen: Menü, Mehrfachauswahl und Autostart zeigen alle denselben Fortschritt.
@MainActor @Observable
final class WorkTracker {
    static let shared = WorkTracker()
    var progress: WorkProgress?
    /// Der zuletzt abgeschlossene Durchlauf, damit sich die Ergebnisse danach noch ansehen lassen.
    var lastReport: WorkProgress?
    var isBusy: Bool { progress != nil }
    func cancel() { progress?.cancelled = true }

    private func label(_ item: Item) -> String {
        [item.title, item.creator].filter { !$0.isEmpty }.joined(separator: " – ")
    }

    /// Fragt Preise ab. Bei mehreren Artikeln mit Pause zwischen den Anfragen (API-Limits).
    /// `pauseMs`: Pause zwischen zwei Artikeln. Der automatische Abruf nimmt sich mehr Zeit, damit die App bedienbar bleibt.
    func refreshValues(_ items: [Item], pauseMs: Int = 1100) async {
        guard progress == nil, !items.isEmpty else { return }
        progress = WorkProgress(title: String(localized: "Preise"), total: items.count)
        for item in items {
            if progress?.cancelled == true { break }
            progress?.current = label(item)
            progress?.source = ""
            let before = item.valueMedian
            let euro: (Double?) -> String = { $0?.formatted(.currency(code: "EUR")) ?? "–" }
            if let error = await item.refreshValue(status: { [self] in progress?.source = $0 }) {
                progress?.failed += 1
                progress?.log.append(.init(title: label(item), outcome: .failed, detail: error))
            } else if before == nil {
                progress?.added += 1
                progress?.log.append(.init(title: label(item), outcome: .added, detail: euro(item.valueMedian)))
            } else if abs((item.valueMedian ?? 0) - (before ?? 0)) >= 0.005 {
                progress?.updated += 1
                progress?.log.append(.init(title: label(item), outcome: .updated, detail: "\(euro(before)) → \(euro(item.valueMedian))"))
            } else {
                progress?.unchanged += 1
                progress?.log.append(.init(title: label(item), outcome: .unchanged, detail: euro(item.valueMedian)))
            }
            progress?.done += 1
            if items.count > 1 { try? await Task.sleep(for: .milliseconds(pauseMs)) }
        }
        lastReport = progress
        progress = nil
    }

    /// Gleicht den Bestand gegen einen Anbieter ab. Füllt leere Felder; mit `overwrite` ersetzt es auch abweichende Angaben
    /// (Autor, Verlag, Jahr, Seiten, Genre, Beschreibung). Titel, Cover und eigene Angaben (Notizen, Zustand …) bleiben.
    /// Liefert eine Zusammenfassung, oder nil, wenn gerade etwas anderes läuft.
    func updateCatalog(_ items: [Item], provider: CatalogProvider, overwrite: Bool) async -> String? {
        guard progress == nil else { return nil }
        let todo = items.filter { !$0.barcode.isEmpty && provider.kinds.contains($0.kind) }
        let skipped = items.count - todo.count
        guard !todo.isEmpty else {
            return String(localized: "Keine passenden Artikel mit Strichcode für \(provider.name).")
        }
        progress = WorkProgress(title: String(localized: "Bestand abgleichen"), total: todo.count)
        progress?.source = provider.name
        let lookup = LookupService()
        var cancelled = false
        for item in todo {
            if progress?.cancelled == true { cancelled = true; break }
            progress?.current = label(item)
            guard let d = await lookup.draft(code: item.barcode, kind: item.kind, provider: provider) else {
                progress?.failed += 1; progress?.done += 1
                progress?.log.append(.init(title: label(item), outcome: .failed, detail: String(localized: "Bei \(provider.name) nicht gefunden (Code \(item.barcode))")))
                try? await Task.sleep(for: .milliseconds(700)); continue
            }
            var filled = false, replaced = false
            var fields: [String] = []
            var name = ""
            func apply(_ isEmpty: Bool, _ differs: Bool, _ set: () -> Void) {
                if isEmpty { set(); filled = true; fields.append(name) } else if overwrite, differs { set(); replaced = true; fields.append(name) }
            }
            if !d.creator.isEmpty { name = String(localized: "Autor / Interpret"); apply(item.creator.isEmpty, item.creator != d.creator) { item.creator = d.creator } }
            if !d.publisher.isEmpty { name = String(localized: "Verlag / Label"); apply(item.publisher.isEmpty, item.publisher != d.publisher) { item.publisher = d.publisher } }
            if !d.language.isEmpty { name = String(localized: "Sprache"); apply(item.language.isEmpty, item.language != d.language) { item.language = d.language } }
            if !d.genre.isEmpty { name = String(localized: "Genre"); apply(item.genre.isEmpty, item.genre != d.genre) { item.genre = d.genre } }
            if !d.summary.isEmpty { name = String(localized: "Beschreibung"); apply(item.summary.isEmpty, item.summary != d.summary) { item.summary = d.summary } }
            if let y = d.year { name = String(localized: "Jahr"); apply(item.year == nil, item.year != y) { item.year = y } }
            if let p = d.pageCount { name = String(localized: "Seiten"); apply(item.pageCount == nil, item.pageCount != p) { item.pageCount = p } }
            if item.discogsID == nil, let id = d.discogsID { item.discogsID = id; filled = true }
            let what = fields.joined(separator: ", ")
            if replaced { progress?.updated += 1; progress?.log.append(.init(title: label(item), outcome: .updated, detail: what)) }
            else if filled { progress?.added += 1; progress?.log.append(.init(title: label(item), outcome: .added, detail: what)) }
            else { progress?.unchanged += 1; progress?.log.append(.init(title: label(item), outcome: .unchanged, detail: String(localized: "Alles schon vorhanden"))) }
            progress?.done += 1
            try? await Task.sleep(for: .milliseconds(700))   // Limits der Anbieter respektieren
        }
        let p = progress
        lastReport = p
        progress = nil
        guard let p else { return nil }
        var s = String(localized: "\(provider.name): \(p.added) ergänzt, \(p.updated) geändert, \(p.unchanged) unverändert, \(p.failed) nicht gefunden.")
        if skipped > 0 { s += " " + String(localized: "\(skipped) Artikel ohne passenden Typ oder Strichcode übersprungen.") }
        if cancelled { s += " " + String(localized: "Abgebrochen.") }
        return s
    }

    /// Prüft die Preise der Fundstellen auf der Wunschliste; liefert die Zahl der erreichten Zielpreise.
    func checkWishPrices(_ items: [Item]) async -> Int {
        guard progress == nil else { return 0 }
        let todo = items.filter { $0.isWishlist && URL(string: $0.sourceURL)?.host != nil }
        guard !todo.isEmpty else { return 0 }
        progress = WorkProgress(title: String(localized: "Wunschlisten-Preise"), total: todo.count)
        var reached = 0
        for item in todo {
            if progress?.cancelled == true { break }
            progress?.current = label(item)
            progress?.source = URL(string: item.sourceURL)?.host ?? ""
            let before = item.foundPrice
            let euro: (Double?) -> String = { $0?.formatted(.currency(code: "EUR")) ?? "–" }
            if let error = await WishPrice.check(item) { progress?.failed += 1; progress?.log.append(.init(title: label(item), outcome: .failed, detail: "\(error)")) }
            else if before == nil { progress?.added += 1; progress?.log.append(.init(title: label(item), outcome: .added, detail: euro(item.foundPrice))) }
            else if before != item.foundPrice { progress?.updated += 1; progress?.log.append(.init(title: label(item), outcome: .updated, detail: "\(euro(before)) → \(euro(item.foundPrice))")) }
            else { progress?.unchanged += 1; progress?.log.append(.init(title: label(item), outcome: .unchanged, detail: euro(item.foundPrice))) }
            if let t = item.wishPrice, let f = item.foundPrice, f <= t { reached += 1 }
            progress?.done += 1
            try? await Task.sleep(for: .milliseconds(800))
        }
        lastReport = progress
        progress = nil
        return reached
    }

    /// Sucht fehlende Cover und Daten.
    func enrich(_ items: [Item]) async -> Int {
        guard progress == nil else { return 0 }
        progress = WorkProgress(title: String(localized: "Cover und Daten"), total: items.filter { $0.coverData == nil }.count)
        let n = await Enrichment.run(items) { [self] done, total, name in
            progress?.total = total; progress?.done = done; progress?.current = name
        }
        progress = nil
        return n
    }
}

struct WorkProgressBar: View {
    let progress: WorkProgress
    var onCancel: (() -> Void)?
    /// Klick auf eine Zahl öffnet die Detailansicht für dieses Ergebnis.
    var onDetail: ((WorkProgress.Outcome) -> Void)?

    @ViewBuilder private func chip(_ outcome: WorkProgress.Outcome, _ n: Int, _ text: String) -> some View {
        if n > 0 {
            Button { onDetail?(outcome) } label: { Text("· \(text)").foregroundStyle(outcome.color) }
                .buttonStyle(.plain)
                .help("Zeigt, welche Artikel das betrifft")
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    ProgressView(value: progress.fraction).frame(maxWidth: 260)
                    Text("\(progress.title): \(progress.done) von \(progress.total)").monospacedDigit()
                    Text("· Dauer \(WorkProgress.clock(progress.elapsed))").foregroundStyle(.secondary).monospacedDigit()
                    if let r = progress.remaining {
                        Text("· noch ca. \(WorkProgress.clock(r))").foregroundStyle(.secondary).monospacedDigit()
                    }
                    chip(.added, progress.added, String(localized: "\(progress.added) neu"))
                    chip(.updated, progress.updated, String(localized: "\(progress.updated) aktualisiert"))
                    chip(.unchanged, progress.unchanged, String(localized: "\(progress.unchanged) unverändert"))
                    chip(.failed, progress.failed, String(localized: "\(progress.failed) ohne Ergebnis"))
                    Spacer()
                    if let onCancel { Button("Abbrechen", action: onCancel).buttonStyle(.borderless) }
                }
                if !progress.current.isEmpty {
                    Label("Gerade: \(progress.current)" + (progress.source.isEmpty ? "" : String(localized: " · Quelle: \(progress.source)")),
                          systemImage: "arrow.right.circle")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
    }
}

/// Detailansicht eines Durchlaufs: welche Artikel neu sind, geändert wurden, unverändert blieben oder nichts lieferten.
struct WorkReportSheet: View {
    let report: WorkProgress
    @State var filter: WorkProgress.Outcome?
    @Environment(\.dismiss) private var dismiss

    private var rows: [WorkProgress.Entry] { filter.map { f in report.log.filter { $0.outcome == f } } ?? report.log }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(report.title).font(.headline)
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(14)
            Picker("Anzeige", selection: $filter) {
                Text("Alle (\(report.log.count))").tag(WorkProgress.Outcome?.none)
                ForEach(WorkProgress.Outcome.allCases) { o in
                    Text("\(o.label) (\(report.count(o)))").tag(WorkProgress.Outcome?.some(o))
                }
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(.horizontal, 14).padding(.bottom, 10)
            Divider()
            if rows.isEmpty {
                ContentUnavailableView("Nichts in dieser Gruppe", systemImage: "tray")
            } else {
                List(rows) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: e.outcome.symbol).foregroundStyle(e.outcome.color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title).lineLimit(2)
                            if !e.detail.isEmpty { Text(e.detail).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .frame(width: 560, height: 520)
    }
}

// Diese kleinen Ansichten lesen den Fortschritt selbst. So wird nur sie bei jedem Schritt neu gezeichnet und nicht das ganze
// Fenster – sonst schließt sich ein geöffnetes Kontextmenü, sobald der nächste Artikel abgefragt wird.

struct WorkBarHost: View {
    private let work = WorkTracker.shared
    var onDetail: (WorkProgress.Outcome) -> Void
    var body: some View {
        if let progress = work.progress {
            WorkProgressBar(progress: progress, onCancel: { work.cancel() }, onDetail: onDetail)
        }
    }
}

struct WorkReportHost: View {
    private let work = WorkTracker.shared
    let filter: WorkProgress.Outcome?
    var body: some View {
        if let report = work.progress ?? work.lastReport { WorkReportSheet(report: report, filter: filter) }
    }
}

struct LastReportButton: View {
    private let work = WorkTracker.shared
    var action: () -> Void
    var body: some View {
        if work.lastReport != nil || work.progress != nil {
            Button("Ergebnisse des letzten Durchlaufs …", systemImage: "list.bullet.rectangle", action: action)
        }
    }
}
