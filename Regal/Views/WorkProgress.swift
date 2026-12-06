import SwiftUI

/// Fortschritt einer längeren Abfrage (z. B. Preise für viele Artikel): geschafft, Gesamtzahl und Restzeit.
struct WorkProgress: Equatable {
    var title: String
    var done = 0
    var total: Int
    var start = Date.now
    var cancelled = false

    var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }

    /// Geschätzte Restzeit, erst nach ein paar Schritten verlässlich.
    var remainingText: String? {
        guard done >= 2, done < total else { return nil }
        let perItem = Date.now.timeIntervalSince(start) / Double(done)
        let secs = Int((perItem * Double(total - done)).rounded())
        if secs < 5 { return "noch wenige Sekunden" }
        if secs < 90 { return "noch ca. \(secs) Sek." }
        return "noch ca. \((secs + 30) / 60) Min."
    }
}

struct WorkProgressBar: View {
    let progress: WorkProgress
    var onCancel: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            ProgressView(value: progress.fraction).frame(maxWidth: 260)
            Text("\(progress.title) \(progress.done) von \(progress.total)")
                .monospacedDigit()
            if let r = progress.remainingText { Text("· \(r)").foregroundStyle(.secondary) }
            Spacer()
            if let onCancel { Button("Abbrechen", action: onCancel).buttonStyle(.borderless) }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
    }
}
