import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Etiketten und Regalschilder drucken (PDF für Etikettenbögen im A4-Format).
struct LabelSheet: View {
    let all: [Item]
    let selected: [Item]
    let current: [Item]
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case items, locations
        var id: String { rawValue }
        var label: String { self == .items ? String(localized: "Artikel-Etiketten") : String(localized: "Standort-Schilder") }
    }
    enum Scope: String, CaseIterable, Identifiable {
        case selection, current, owned
        var id: String { rawValue }
    }

    @AppStorage("labelMode") private var mode = Mode.items
    @AppStorage("labelScope") private var scope = Scope.current
    @AppStorage("labelLayout") private var layoutID = "3x8"
    @AppStorage("labelCode") private var code = CodeStyle.qr
    @AppStorage("labelCreator") private var showCreator = true
    @AppStorage("labelLocation") private var showLocation = true
    @AppStorage("labelBorder") private var border = false
    @State private var skip = 0
    @State private var message: String?
    @State private var document = ExportDocument(data: Data())
    @State private var showExporter = false

    private static func countLabel(_ n: Int, _ pages: Int) -> String {
        if n == 0 { return String(localized: "Keine Etiketten zu drucken.") }
        if pages == 1 { return String(localized: "\(n) Etiketten auf 1 Seite") }
        return String(localized: "\(n) Etiketten auf \(pages) Seiten")
    }

    private var layout: LabelLayout { LabelLayout.all.first { $0.id == layoutID } ?? LabelLayout.all[0] }

    private var source: [Item] {
        switch scope {
        case .selection: selected
        case .current: current
        case .owned: all.filter(\.isOwned)
        }
    }

    private var entries: [LabelEntry] {
        mode == .items
            ? LabelPDF.entries(for: source, creator: showCreator, location: showLocation)
            : LabelPDF.locationEntries(for: source)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Art", selection: $mode) { ForEach(Mode.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.segmented)
                    Picker("Welche Artikel", selection: $scope) {
                        Text("Auswahl (\(selected.count))").tag(Scope.selection)
                        Text("Aktuelle Ansicht (\(current.count))").tag(Scope.current)
                        Text("Alles im Regal").tag(Scope.owned)
                    }
                    if mode == .locations {
                        Text("Ein Schild pro Standort, den die Artikel tragen (Feld „Standort“ im Informationsbereich). Der QR-Code enthält den Ortsnamen.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Bogen") {
                    Picker("Etikettenformat", selection: $layoutID) {
                        ForEach(LabelLayout.all) { Text($0.name).tag($0.id) }
                    }
                    Stepper("Erstes Etikett: Nr. \(skip + 1)", value: $skip, in: 0...(layout.perPage - 1))
                        .help("Für angebrochene Bögen: Die ersten Plätze bleiben leer.")
                    Toggle("Schnittrahmen zeichnen", isOn: $border)
                }
                Section("Inhalt") {
                    Picker("Code", selection: $code) { ForEach(CodeStyle.allCases) { Text($0.label).tag($0) } }
                    if mode == .items {
                        Toggle("Autor / Interpret und Jahr", isOn: $showCreator)
                        Toggle("Standort", isOn: $showLocation)
                        Text("Der Code enthält den Strichcode (EAN/ISBN). Fehlt er, die interne Kennung. Beide liest der Verleih-Scan.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    let n = entries.count
                    let pages = LabelPDF.pageCount(entries: n, skip: skip, layout: layout)
                    Text(Self.countLabel(n, pages))
                        .foregroundStyle(.secondary)
                    Text("Die Maße gelten für gängige A4-Etikettenbögen (Avery Zweckform und ähnliche). Drucke zuerst auf normalem Papier und prüfe mit dem Bogen gegen das Licht. Beim Drucken „Tatsächliche Größe“ wählen.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let message { Text(message).font(.caption).foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Vorschau und Drucken", systemImage: "printer") { preview() }
                    .disabled(entries.isEmpty)
                Button("PDF sichern …", systemImage: "square.and.arrow.down") {
                    document = ExportDocument(data: makePDF())
                    showExporter = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(entries.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 520, height: 600)
        .fileExporter(isPresented: $showExporter, document: document, contentType: .pdf,
                      defaultFilename: mode == .items ? String(localized: "Regal-Etiketten") : String(localized: "Regal-Standorte")) { result in
            if case .failure(let e) = result { message = e.localizedDescription }
        }
        .onChange(of: layoutID) { _, _ in skip = min(skip, layout.perPage - 1) }
    }

    private func makePDF() -> Data {
        LabelPDF.make(entries, layout: layout, style: code, border: border, skip: skip)
    }

    private func preview() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Regal-Etiketten.pdf")
        do {
            try makePDF().write(to: url, options: .atomic)
            Platform.open(url)
        } catch { message = error.localizedDescription }
    }
}
