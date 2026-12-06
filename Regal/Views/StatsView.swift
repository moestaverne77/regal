import Charts
import SwiftData
import SwiftUI

struct StatsView: View {
    let items: [Item]
    let snapshots: [ValueSnapshot]
    var sold: [Item] = []

    private struct Point: Identifiable { let id = UUID(); let label: String; let value: Double }
    private struct SeriesPoint: Identifiable { let id = UUID(); let date: Date; let total: Double }

    private var totalValue: Double { items.compactMap(\.valueMedian).reduce(0, +) }
    private var paidItems: [Item] { items.filter { $0.purchasePrice != nil && $0.valueMedian != nil } }
    private var paid: Double { paidItems.compactMap(\.purchasePrice).reduce(0, +) }
    private var worthOfPaid: Double { paidItems.compactMap(\.valueMedian).reduce(0, +) }

    private var byKind: [Point] {
        MediaKind.allCases.compactMap { k in
            let n = items.filter { $0.kind == k }.count
            return n > 0 ? Point(label: k.singular, value: Double(n)) : nil
        }
    }
    private var valueByKind: [Point] {
        MediaKind.allCases.compactMap { k in
            let v = items.filter { $0.kind == k }.compactMap(\.valueMedian).reduce(0, +)
            return v > 0 ? Point(label: k.singular, value: v) : nil
        }
    }
    private var byDecade: [Point] {
        Dictionary(grouping: items.compactMap(\.year).filter { $0 > 1000 }, by: { $0 / 10 * 10 })
            .map { Point(label: String(localized: "\($0.key)er"), value: Double($0.value.count)) }
            .sorted { $0.label < $1.label }
    }
    private var topGenres: [Point] {
        Dictionary(grouping: items.map(\.primaryGenre).filter { !$0.isEmpty }, by: { $0 })
            .map { Point(label: $0.key, value: Double($0.value.count)) }
            .sorted { $0.value > $1.value }.prefix(8).map { $0 }
    }
    private var series: [SeriesPoint] {
        let ids = Set(items.map(\.persistentModelID))
        let relevant = snapshots.filter { s in s.item.map { ids.contains($0.persistentModelID) } ?? false }
        var last: [PersistentIdentifier: Double] = [:]
        return Dictionary(grouping: relevant, by: \.date).sorted { $0.key < $1.key }.map { date, group in
            for s in group { if let id = s.item?.persistentModelID { last[id] = s.median } }
            return SeriesPoint(date: date, total: last.values.reduce(0, +))
        }
    }

    var body: some View {
        Form {
            Section("Überblick") {
                LabeledContent("Artikel", value: "\(items.count)")
                LabeledContent("Geschätzter Gesamtwert", value: totalValue.formatted(.currency(code: "EUR")))
                if !paidItems.isEmpty {
                    LabeledContent("Eingekauft für", value: paid.formatted(.currency(code: "EUR")))
                    LabeledContent("Gewinn / Verlust") {
                        let diff = worthOfPaid - paid
                        Text(diff.formatted(.currency(code: "EUR").sign(strategy: .always())))
                            .foregroundStyle(diff >= 0 ? Color.green : Color.red)
                    }
                }
                LabeledContent("Verliehen", value: "\(items.filter { $0.activeLoan != nil }.count)")
            }

            if !sold.isEmpty {
                Section("Verkäufe") {
                    let income = sold.compactMap(\.soldPrice).reduce(0, +)
                    LabeledContent("Verkaufte Artikel", value: "\(sold.count)")
                    LabeledContent("Einnahmen", value: income.formatted(.currency(code: "EUR")))
                    let withCost = sold.filter { $0.soldPrice != nil && $0.purchasePrice != nil }
                    if !withCost.isEmpty {
                        let diff = withCost.compactMap(\.soldPrice).reduce(0, +) - withCost.compactMap(\.purchasePrice).reduce(0, +)
                        LabeledContent("Gewinn / Verlust (mit Einkaufspreis)") {
                            Text(diff.formatted(.currency(code: "EUR").sign(strategy: .always())))
                                .foregroundStyle(diff >= 0 ? Color.green : Color.red)
                        }
                    }
                }
            }

            Section("Wert im Zeitverlauf") {
                if series.count >= 2 {
                    Chart(series) {
                        LineMark(x: .value("Datum", $0.date), y: .value("Wert in €", $0.total))
                        PointMark(x: .value("Datum", $0.date), y: .value("Wert in €", $0.total))
                    }
                    .frame(height: 180)
                    .accessibilityLabel("Gesamtwert über die Zeit")
                } else {
                    Text("Der Verlauf entsteht, sobald Preise an mindestens zwei verschiedenen Tagen ermittelt wurden.")
                        .foregroundStyle(.secondary)
                }
            }

            if !byKind.isEmpty {
                Section("Nach Typ") {
                    bars(byKind, axis: String(localized: "Anzahl"))
                    if !valueByKind.isEmpty { bars(valueByKind, axis: String(localized: "Wert in €")) }
                }
            }
            if !byDecade.isEmpty { Section("Nach Jahrzehnt") { bars(byDecade, axis: String(localized: "Anzahl")) } }
            if !topGenres.isEmpty {
                Section("Häufigste Genres") {
                    ForEach(topGenres) { LabeledContent($0.label, value: "\(Int($0.value))") }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func bars(_ data: [Point], axis: String) -> some View {
        Chart(data) { BarMark(x: .value("Kategorie", $0.label), y: .value(axis, $0.value)) }
            .frame(height: 150)
            .accessibilityLabel(axis)
    }
}
