import SwiftUI

struct ValueChangeEntry: Identifiable {
    let item: Item
    let before: Double
    let now: Double
    let since: Date
    var id: String { item.uid }
    var delta: Double { now - before }
}

/// Liste der Artikel, deren Wert sich in den letzten 30 Tagen geändert hat (Aufbau wie der iCloud-Verlauf).
struct ValueChangeList: View {
    let entries: [ValueChangeEntry]
    var onSelect: (Item) -> Void

    private var changed: [ValueChangeEntry] {
        entries.filter { abs($0.delta) >= 0.005 }.sorted { abs($0.delta) > abs($1.delta) }
    }
    private func money(_ v: Double, sign: Bool = false) -> String {
        let f = FloatingPointFormatStyle<Double>.Currency(code: "EUR").precision(.fractionLength(2))
        return v.formatted(sign ? f.sign(strategy: .always()) : f)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wertänderungen der letzten 30 Tage").font(.headline)
            if changed.isEmpty {
                Text("Keine Änderungen.").font(.caption).foregroundStyle(.secondary)
            } else {
                let total = changed.reduce(0) { $0 + $1.delta }
                LabeledContent("\(changed.count) Artikel", value: money(total, sign: true)).font(.caption)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(changed) { e in
                            Button { onSelect(e.item) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Image(systemName: e.delta > 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                                        .foregroundStyle(e.delta > 0 ? Color.green : Color.red)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(e.item.title).font(.caption).lineLimit(1)
                                        Text("\(money(e.before)) → \(money(e.now)) · seit \(e.since.formatted(date: .abbreviated, time: .omitted))")
                                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    Text(money(e.delta, sign: true))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(e.delta > 0 ? Color.green : Color.red)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .padding(14)
        .frame(minWidth: 360, idealWidth: 400)
    }
}
