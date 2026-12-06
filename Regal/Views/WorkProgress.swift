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
    func refreshValues(_ items: [Item]) async {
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
            if items.count > 1 { try? await Task.sleep(for: .milliseconds(1100)) }
        }
        progress = nil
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
