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
            if await item.refreshValue(status: { [self] in progress?.source = $0 }) != nil {
                progress?.failed += 1
            } else if before == nil {
                progress?.added += 1
            } else if abs((item.valueMedian ?? 0) - (before ?? 0)) >= 0.005 {
                progress?.updated += 1
            } else {
                progress?.unchanged += 1
            }
            progress?.done += 1
            if items.count > 1 { try? await Task.sleep(for: .milliseconds(pauseMs)) }
        }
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
                try? await Task.sleep(for: .milliseconds(700)); continue
            }
            var filled = false, replaced = false
            func apply(_ isEmpty: Bool, _ differs: Bool, _ set: () -> Void) {
                if isEmpty { set(); filled = true } else if overwrite, differs { set(); replaced = true }
            }
            if !d.creator.isEmpty { apply(item.creator.isEmpty, item.creator != d.creator) { item.creator = d.creator } }
            if !d.publisher.isEmpty { apply(item.publisher.isEmpty, item.publisher != d.publisher) { item.publisher = d.publisher } }
            if !d.language.isEmpty { apply(item.language.isEmpty, item.language != d.language) { item.language = d.language } }
            if !d.genre.isEmpty { apply(item.genre.isEmpty, item.genre != d.genre) { item.genre = d.genre } }
            if !d.summary.isEmpty { apply(item.summary.isEmpty, item.summary != d.summary) { item.summary = d.summary } }
            if let y = d.year { apply(item.year == nil, item.year != y) { item.year = y } }
            if let p = d.pageCount { apply(item.pageCount == nil, item.pageCount != p) { item.pageCount = p } }
            if item.discogsID == nil, let id = d.discogsID { item.discogsID = id; filled = true }
            if replaced { progress?.updated += 1 } else if filled { progress?.added += 1 } else { progress?.unchanged += 1 }
            progress?.done += 1
            try? await Task.sleep(for: .milliseconds(700))   // Limits der Anbieter respektieren
        }
        let p = progress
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
            if await WishPrice.check(item) != nil { progress?.failed += 1 }
            else if before == nil { progress?.added += 1 }
            else if before != item.foundPrice { progress?.updated += 1 }
            else { progress?.unchanged += 1 }
            if let t = item.wishPrice, let f = item.foundPrice, f <= t { reached += 1 }
            progress?.done += 1
            try? await Task.sleep(for: .milliseconds(800))
        }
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
                    if progress.added > 0 { Text("· \(progress.added) neu").foregroundStyle(.green) }
                    if progress.updated > 0 { Text("· \(progress.updated) aktualisiert").foregroundStyle(.blue) }
                    if progress.unchanged > 0 { Text("· \(progress.unchanged) unverändert").foregroundStyle(.secondary) }
                    if progress.failed > 0 { Text("· \(progress.failed) ohne Ergebnis").foregroundStyle(.orange) }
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
