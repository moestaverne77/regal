import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Export mit Vorlage: Webseite, Tabelle, Textliste oder eine eigene Vorlage mit Platzhaltern.
struct ExportTemplateSheet: View {
    let all: [Item]
    let current: [Item]
    @Environment(\.dismiss) private var dismiss

    enum Scope: String, CaseIterable, Identifiable {
        case owned, current, wishlist, done
        var id: String { rawValue }
        var label: String {
            switch self {
            case .owned: String(localized: "Alles im Regal")
            case .current: String(localized: "Aktuelle Ansicht")
            case .wishlist: String(localized: "Wunschliste")
            case .done: String(localized: "Erledigte (gelesen, gespielt …)")
            }
        }
    }

    enum Order: String, CaseIterable, Identifiable {
        case title, creator, series, added, finished, value
        var id: String { rawValue }
        var label: String {
            switch self {
            case .title: String(localized: "Titel")
            case .creator: String(localized: "Autor / Interpret (Nachname)")
            case .series: String(localized: "Reihe und Band")
            case .added: String(localized: "Zuletzt hinzugefügt")
            case .finished: String(localized: "Beendet am")
            case .value: String(localized: "Wert")
            }
        }
    }

    @AppStorage("exportTemplateID") private var templateID = "grid"
    @AppStorage("exportCustomBody") private var customBody = ""
    @AppStorage("exportCustomExt") private var customExt = "html"
    @AppStorage("exportScope") private var scope = Scope.owned
    @AppStorage("exportOrder") private var order = Order.title
    @AppStorage("exportGroup") private var group = true
    @State private var title = String(localized: "Mein Regal")
    @State private var working = false
    @State private var message: String?
    @State private var document = ExportDocument(data: Data())
    @State private var showExporter = false
    @State private var showLoader = false
    @State private var showHelp = false

    private var isCustom: Bool { templateID == ExportTemplate.customID }
    private var template: ExportTemplate {
        if isCustom {
            return ExportTemplate(id: ExportTemplate.customID, name: String(localized: "Eigene Vorlage"), ext: customExt, blurb: "", body: customBody)
        }
        return ExportTemplate.find(templateID) ?? .grid
    }

    private var chosen: [Item] {
        let base: [Item]
        switch scope {
        case .owned: base = all.filter(\.isOwned)
        case .current: base = current
        case .wishlist: base = all.filter(\.isWishlist)
        case .done: base = all.filter { $0.isOwned && $0.status == .done }
        }
        let sorted = base.sorted { a, b in
            switch order {
            case .title: a.title.localizedStandardCompare(b.title) == .orderedAscending
            case .creator: SortKey.creator.areInIncreasingOrder(a, b)
            case .series: SeriesInfo.inOrder(a, b)
            case .added: a.addedAt > b.addedAt
            case .finished: (a.finishedAt ?? .distantPast) > (b.finishedAt ?? .distantPast)
            case .value: (a.valueMedian ?? 0) > (b.valueMedian ?? 0)
            }
        }
        guard group else { return sorted }
        // Stabil nach Typ gruppieren, innerhalb des Typs bleibt die gewählte Sortierung.
        return MediaKind.allCases.flatMap { kind in sorted.filter { $0.kind == kind } }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Vorlage", selection: $templateID) {
                        ForEach(ExportTemplate.builtIn) { Text($0.name).tag($0.id) }
                        Text("Eigene Vorlage").tag(ExportTemplate.customID)
                    }
                    if !isCustom { Text(template.blurb).font(.caption).foregroundStyle(.secondary) }
                    TextField("Titel", text: $title)
                }
                Section("Inhalt") {
                    Picker("Umfang", selection: $scope) { ForEach(Scope.allCases) { Text($0.label).tag($0) } }
                    Picker("Sortierung", selection: $order) { ForEach(Order.allCases) { Text($0.label).tag($0) } }
                    Toggle("Nach Typ gruppieren (Bücher, LPs …)", isOn: $group)
                    Text("\(chosen.count) Artikel").font(.caption).foregroundStyle(.secondary)
                }
                if isCustom {
                    Section("Eigene Vorlage") {
                        HStack {
                            Menu("Kopieren von …", systemImage: "doc.on.doc") {
                                ForEach(ExportTemplate.builtIn) { t in
                                    Button(t.name) { customBody = t.body; customExt = t.ext }
                                }
                            }
                            Button("Aus Datei laden …", systemImage: "folder") { showLoader = true }
                            Picker("Dateityp", selection: $customExt) {
                                Text("HTML").tag("html")
                                Text("Markdown").tag("md")
                                Text("Text").tag("txt")
                            }
                            .fixedSize()
                        }
                        TextEditor(text: $customBody)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 180)
                        DisclosureGroup("Platzhalter", isExpanded: $showHelp) {
                            Text(ExportTemplate.placeholderHelp).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if customBody.isEmpty {
                            Text("Beginne mit „Kopieren von …“ und passe die Vorlage an. Die Vorlage bleibt gespeichert.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.red) }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Vorschau", systemImage: "eye") { Task { await make(preview: true) } }
                    .disabled(working || chosen.isEmpty || (isCustom && customBody.isEmpty))
                Button("Sichern …", systemImage: "square.and.arrow.down") { Task { await make(preview: false) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(working || chosen.isEmpty || (isCustom && customBody.isEmpty))
            }
            .padding(12)
        }
        .frame(width: 560, height: isCustom ? 640 : 420)
        .fileExporter(isPresented: $showExporter, document: document,
                      contentType: template.isHTML ? .html : .plainText,
                      defaultFilename: title.isEmpty ? String(localized: "Regal") : title) { result in
            if case .failure(let e) = result { message = e.localizedDescription }
        }
        .fileImporter(isPresented: $showLoader, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { message = String(localized: "Datei konnte nicht gelesen werden."); return }
            customBody = String(decoding: data, as: UTF8.self)
            let ext = url.pathExtension.lowercased()
            customExt = ["md", "markdown"].contains(ext) ? "md" : ext == "txt" ? "txt" : "html"
            message = nil
        }
    }

    @MainActor private func make(preview: Bool) async {
        working = true
        message = nil
        await Task.yield()
        let t = template
        let text = TemplateRenderer.render(t.body, items: chosen, title: title.isEmpty ? String(localized: "Mein Regal") : title,
                                           escapeHTML: t.escapes, groupByKind: group)
        let data = Data(text.utf8)
        working = false
        if preview {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Regal-Vorschau.\(t.ext)")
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
