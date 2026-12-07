import SwiftData
import SwiftUI
import UIKit

/// Teilen-Dialog für eine Datei (Sichern in Dateien, Drucken, AirDrop, Mail …).
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// Versicherungsverzeichnis, Etiketten und Regalschilder als PDF.
struct ReportsView: View {
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]

    // Versicherung
    @AppStorage("insuranceHolder") private var holder = ""
    @AppStorage("insuranceAddress") private var address = ""
    @AppStorage("insurancePhotos") private var withPhotos = true
    @AppStorage("insuranceByValue") private var byValue = false
    @AppStorage("insuranceMinValue") private var minValue = 0.0
    // Etiketten
    @AppStorage("labelMode") private var mode = "items"
    @AppStorage("labelLayout") private var layoutID = "3x8"
    @AppStorage("labelCode") private var code = CodeStyle.qr
    @AppStorage("labelCreator") private var showCreator = true
    @AppStorage("labelLocation") private var showLocation = true
    @AppStorage("labelBorder") private var border = false
    @State private var skip = 0

    @State private var working = false
    @State private var shared: SharedFile?
    @State private var message: String?

    private var insuranceOptions: InsuranceReport.Options {
        InsuranceReport.Options(holder: holder, address: address, withPhotos: withPhotos, minValue: minValue, byValue: byValue)
    }
    private var insuranceList: [Item] { InsuranceReport.selection(items, insuranceOptions) }
    private var layout: LabelLayout { LabelLayout.all.first { $0.id == layoutID } ?? LabelLayout.all[0] }
    private var labelEntries: [LabelEntry] {
        let owned = items.filter(\.isOwned)
        return mode == "items"
            ? LabelPDF.entries(for: owned, creator: showCreator, location: showLocation)
            : LabelPDF.locationEntries(for: owned)
    }

    var body: some View {
        Form {
            Section {
                NavigationLink { IOSExportTemplateView(all: items) } label: {
                    Label("Export mit Vorlage (Webseite, Tabelle, Liste)", systemImage: "doc.text")
                }
            }
            Section {
                TextField("Name", text: $holder, prompt: Text("Vor- und Nachname"))
                TextField("Anschrift", text: $address, prompt: Text("Straße, PLZ Ort"))
                Toggle("Foto des Covers zu jedem Artikel", isOn: $withPhotos)
                Toggle("Teuerste zuerst", isOn: $byValue)
                TextField("Nur Artikel ab", value: $minValue, format: .currency(code: "EUR")).keyboardType(.decimalPad)
                let list = insuranceList
                let value = list.compactMap(\.valueMedian).reduce(0, +)
                LabeledContent("Artikel", value: String(list.count))
                LabeledContent("Geschätzter Wert", value: value.formatted(.currency(code: "EUR")))
                Button("Verzeichnis als PDF erstellen", systemImage: "doc.richtext") { makeInsurance() }
                    .disabled(working || list.isEmpty)
            } header: {
                Text("Versicherungsverzeichnis")
            } footer: {
                Text("Inventarliste für die Hausratversicherung mit Foto, Kaufpreis, Zustand und geschätztem Wert. Mit 0 € kommen alle Artikel hinein.")
            }

            Section {
                Picker("Art", selection: $mode) {
                    Text("Artikel-Etiketten").tag("items")
                    Text("Standort-Schilder").tag("locations")
                }
                .pickerStyle(.segmented)
                Picker("Etikettenformat", selection: $layoutID) {
                    ForEach(LabelLayout.all) { Text($0.name).tag($0.id) }
                }
                Stepper("Erstes Etikett: Nr. \(skip + 1)", value: $skip, in: 0...(layout.perPage - 1))
                Toggle("Schnittrahmen zeichnen", isOn: $border)
                Picker("Code", selection: $code) { ForEach(CodeStyle.allCases) { Text($0.label).tag($0) } }
                if mode == "items" {
                    Toggle("Autor / Interpret und Jahr", isOn: $showCreator)
                    Toggle("Standort", isOn: $showLocation)
                }
                let n = labelEntries.count
                Text(n == 0 ? String(localized: "Keine Etiketten zu drucken.")
                     : String(localized: "\(n) Etiketten auf \(LabelPDF.pageCount(entries: n, skip: skip, layout: layout)) Seite(n)"))
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Etiketten als PDF erstellen", systemImage: "printer") { makeLabels() }
                    .disabled(working || labelEntries.isEmpty)
            } header: {
                Text("Etiketten")
            } footer: {
                Text("Die Maße gelten für gängige A4-Etikettenbögen (Avery Zweckform und ähnliche). Beim Drucken „Tatsächliche Größe“ wählen.")
            }

            if let message { Section { Text(message).foregroundStyle(.red) } }
        }
        .navigationTitle("Berichte und Etiketten")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if working { ProgressView().controlSize(.large).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .onChange(of: layoutID) { _, _ in skip = min(skip, layout.perPage - 1) }
    }

    @MainActor private func makeInsurance() {
        working = true; message = nil
        Task {
            await Task.yield()
            let data = InsuranceReport.pdf(items, options: insuranceOptions)
            working = false
            export(data, name: String(localized: "Regal-Inventarverzeichnis"))
        }
    }

    @MainActor private func makeLabels() {
        working = true; message = nil
        Task {
            await Task.yield()
            let data = LabelPDF.make(labelEntries, layout: layout, style: code, border: border, skip: skip)
            working = false
            export(data, name: mode == "items" ? String(localized: "Regal-Etiketten") : String(localized: "Regal-Standorte"))
        }
    }

    private func export(_ data: Data, name: String) {
        guard !data.isEmpty else { message = String(localized: "Das PDF konnte nicht erstellt werden."); return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf")
        do {
            try data.write(to: url, options: .atomic)
            shared = SharedFile(url: url)
        } catch { message = error.localizedDescription }
    }
}
