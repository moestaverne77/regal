import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sucht Cover neu – auch nach dem Einsortieren. Zeigt Treffer aus mehreren Quellen zur Auswahl.
struct CoverPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: Item

    @State private var term = ""
    @State private var candidates: [CoverCandidate] = []
    @State private var chosen: UUID?
    @State private var loading = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Suchbegriff", text: $term).onSubmit { Task { await search() } }
                Button("Suchen") { Task { await search() } }.disabled(loading)
            }
            .padding()

            Group {
                if loading {
                    ProgressView("Suche in mehreren Quellen …")
                } else if candidates.isEmpty {
                    ContentUnavailableView("Keine Cover gefunden", systemImage: "photo",
                                           description: Text("Ändere den Suchbegriff, ziehe ein Bild hierher, wähle eine Datei oder füge ein Bild aus der Zwischenablage ein."))
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 16)], spacing: 16) {
                            ForEach(candidates) { c in
                                VStack(spacing: 4) {
                                    Image(platform: PlatformImage(data: c.data) ?? PlatformImage())
                                        .resizable().scaledToFit()
                                        .frame(height: 130)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay {
                                            if chosen == c.id {
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .strokeBorder(Color.accentColor, lineWidth: 3)
                                            }
                                        }
                                    Text("\(c.source) · \(Int(c.size.width))×\(Int(c.size.height))")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                .onTapGesture(count: 2) { chosen = c.id; apply() }
                                .onTapGesture { chosen = c.id }
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel("Cover von \(c.source)")
                                .accessibilityAddTraits(chosen == c.id ? [.isButton, .isSelected] : .isButton)
                            }
                        }
                        .padding()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let message { Text(message).font(.callout).foregroundStyle(.secondary).padding(.bottom, 8) }
            Divider()
            HStack {
                Button("Datei wählen …", systemImage: "folder") { chooseFile() }
                Button("Einfügen", systemImage: "doc.on.clipboard") { pasteFromClipboard() }
                Menu("Im Browser suchen", systemImage: "safari") {
                    Button("Google Bilder") { openBrowser("https://www.google.com/search", ["tbm": "isch"], "q") }
                    Button("DuckDuckGo Bilder") { openBrowser("https://duckduckgo.com/", ["iax": "images", "ia": "images"], "q") }
                    Button("Bing Bilder") { openBrowser("https://www.bing.com/images/search", [:], "q") }
                }
                .fixedSize()
                Spacer()
                if item.coverData != nil {
                    Button("Cover entfernen", role: .destructive) { item.coverData = nil; dismiss() }
                }
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Übernehmen") { apply() }.keyboardShortcut(.defaultAction).disabled(chosen == nil)
            }
            .padding()
        }
        .frame(width: 660, height: 540)
        .coverDrop(onCover: { addOwn($0) }, onFail: { message = $0 })
        .task {
            term = "\(item.title) \(item.creator)".trimmingCharacters(in: .whitespaces)
            await search()
        }
    }

    /// Direkt über das Öffnen-Fenster (zuverlässiger als fileImporter innerhalb eines Dialogs).
    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Wähle ein Bild als Cover")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if let data = try? Data(contentsOf: url) { addOwn(data) } else { message = String(localized: "Datei konnte nicht gelesen werden.") }
        }
    }

    private func search() async {
        loading = true; message = nil; chosen = nil
        candidates = await CoverFinder().candidates(barcode: item.barcode, query: term, kind: item.kind)
        chosen = candidates.first?.id
        loading = false
    }

    private func apply() {
        guard let c = candidates.first(where: { $0.id == chosen }) else { return }
        item.coverData = c.data
        dismiss()
    }

    private func addOwn(_ data: Data) {
        guard let image = NSImage(data: data), let rep = image.representations.first else {
            message = String(localized: "Das ist kein lesbares Bild."); return
        }
        let c = CoverCandidate(source: String(localized: "Eigenes Bild"), data: CoverImage.optimized(data),
                               size: CGSize(width: rep.pixelsWide, height: rep.pixelsHigh))
        candidates.insert(c, at: 0)
        chosen = c.id
    }

    private func pasteFromClipboard() {
        guard let image = NSImage(pasteboard: .general), let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            message = String(localized: "In der Zwischenablage liegt kein Bild."); return
        }
        addOwn(png)
    }

    private func openBrowser(_ base: String, _ extra: [String: String], _ queryKey: String) {
        var c = URLComponents(string: base)!
        c.queryItems = extra.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: queryKey, value: term + String(localized: " Cover"))]
        if let url = c.url { NSWorkspace.shared.open(url) }
        message = String(localized: "Bild im Browser kopieren (Rechtsklick › Bild kopieren) und hier auf „Einfügen“ klicken.")
    }
}
