import SwiftUI

/// Export mit Vorlage: Webseite, Tabelle, Textliste oder eine eigene Vorlage mit Platzhaltern.
struct IOSExportTemplateView: View {
    let all: [Item]

    enum Scope: String, CaseIterable, Identifiable {
        case owned, wishlist, done
        var id: String { rawValue }
        var label: String {
            switch self {
            case .owned: String(localized: "Alles im Regal")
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
    @State private var shared: SharedFile?
    @State private var message: String?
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
        return MediaKind.allCases.flatMap { kind in sorted.filter { $0.kind == kind } }
    }

    var body: some View {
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
                    TextEditor(text: $customBody)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 200)
                    DisclosureGroup("Platzhalter", isExpanded: $showHelp) {
                        Text(ExportTemplate.placeholderHelp).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    if customBody.isEmpty {
                        Text("Beginne mit „Kopieren von …“ und passe die Vorlage an. Die Vorlage bleibt gespeichert.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button("Exportieren und teilen …", systemImage: "square.and.arrow.up") { make() }
                    .disabled(chosen.isEmpty || (isCustom && customBody.isEmpty))
            }
            if let message { Text(message).font(.caption).foregroundStyle(.red) }
        }
        .navigationTitle("Export mit Vorlage")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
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

    private func make() {
        message = nil
        let t = template
        let text = TemplateRenderer.render(t.body, items: chosen, title: title.isEmpty ? String(localized: "Mein Regal") : title,
                                           escapeHTML: t.escapes, groupByKind: group)
        let name = (title.isEmpty ? "Regal" : title).replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).\(t.ext)")
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            shared = SharedFile(url: url)
        } catch { message = error.localizedDescription }
    }
}
