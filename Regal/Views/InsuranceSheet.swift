import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Inventarverzeichnis für die Versicherung als PDF.
struct InsuranceSheet: View {
    let items: [Item]
    @Environment(\.dismiss) private var dismiss

    @AppStorage("insuranceHolder") private var holder = ""
    @AppStorage("insuranceAddress") private var address = ""
    @AppStorage("insurancePhotos") private var withPhotos = true
    @AppStorage("insuranceByValue") private var byValue = false
    @AppStorage("insuranceMinValue") private var minValue = 0.0
    @State private var working = false
    @State private var message: String?
    @State private var document = ExportDocument(data: Data())
    @State private var showExporter = false

    private var options: InsuranceReport.Options {
        InsuranceReport.Options(holder: holder, address: address, withPhotos: withPhotos, minValue: minValue, byValue: byValue)
    }
    private var list: [Item] { InsuranceReport.selection(items, options) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Angaben im Bericht") {
                    TextField("Name", text: $holder, prompt: Text("Vor- und Nachname"))
                    TextField("Anschrift", text: $address, prompt: Text("Straße, PLZ Ort"))
                }
                Section("Umfang") {
                    Toggle("Foto des Covers zu jedem Artikel", isOn: $withPhotos)
                    Toggle("Teuerste zuerst (statt nach Typ und Titel)", isOn: $byValue)
                    TextField("Nur Artikel ab", value: $minValue, format: .currency(code: "EUR"))
                    Text("Mit 0 € kommen alle Artikel in den Bericht. Für die Versicherung reichen oft die wertvollen Stücke.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Vorschau der Summen") {
                    let paid = list.compactMap(\.purchasePrice).reduce(0, +)
                    let value = list.compactMap(\.valueMedian).reduce(0, +)
                    LabeledContent("Artikel", value: String(list.count))
                    LabeledContent("Kaufpreise (soweit eingetragen)", value: paid.formatted(.currency(code: "EUR")))
                    LabeledContent("Geschätzter Wert", value: value.formatted(.currency(code: "EUR")))
                    let noPrice = list.filter { $0.valueMedian == nil }.count
                    if noPrice > 0 {
                        Label("\(noPrice) Artikel haben noch keinen Wert. „Alle Preise aktualisieren“ holt ihn.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("\(InsuranceReport.pageCount(items: list.count)) Seiten")
                        .font(.caption).foregroundStyle(.secondary)
                    if let message { Text(message).font(.caption).foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Vorschau", systemImage: "eye") { Task { await make(preview: true) } }
                    .disabled(working || list.isEmpty)
                Button("PDF sichern …", systemImage: "square.and.arrow.down") { Task { await make(preview: false) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(working || list.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 520, height: 560)
        .fileExporter(isPresented: $showExporter, document: document, contentType: .pdf,
                      defaultFilename: String(localized: "Regal-Inventarverzeichnis")) { result in
            if case .failure(let e) = result { message = e.localizedDescription }
        }
    }

    @MainActor private func make(preview: Bool) async {
        working = true
        message = nil
        await Task.yield()
        let data = InsuranceReport.pdf(items, options: options)
        working = false
        if preview {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(String(localized: "Regal-Inventarverzeichnis.pdf"))
            do {
                try data.write(to: url, options: .atomic)
                NSWorkspace.shared.open(url)
            } catch { message = error.localizedDescription }
        } else {
            document = ExportDocument(data: data)
            showExporter = true
        }
    }
}
