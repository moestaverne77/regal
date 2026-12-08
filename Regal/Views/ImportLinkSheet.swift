import AppKit
import SwiftData
import SwiftUI

/// Artikel aus einem Produktlink übernehmen (zum Beispiel direkt auf die Wunschliste).
struct ImportLinkSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var info: PageInfo?
    @State private var cover: Data?
    @State private var title = ""
    @State private var creator = ""
    @State private var kind: MediaKind = .book
    @State private var priceText = ""
    @State private var wishlist = true
    @State private var loading = false
    @State private var error: String?

    /// Mit Daten aus der Browser-Vorschau vorbelegt.
    init(prefill: PageInfo? = nil) {
        if let prefill { _info = State(initialValue: prefill); _urlText = State(initialValue: prefill.url.absoluteString) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Aus Link übernehmen").font(.headline)
                Spacer()
            }
            .padding()
            Divider()
            Form {
                Section {
                    HStack {
                        TextField("Adresse der Detailseite", text: $urlText, prompt: Text("https://…"))
                            .onSubmit { Task { await load() } }
                        Button("Abrufen", systemImage: "arrow.down.circle") { Task { await load() } }
                            .disabled(loading || URL(string: urlText.trimmingCharacters(in: .whitespaces))?.host == nil)
                    }
                    if loading { ProgressView().controlSize(.small) }
                    if let error { Text(error).font(.callout).foregroundStyle(.red) }
                } footer: {
                    Text("Kopiere die Adresse der Artikelseite (Shop, Marktplatz, Katalog) und füge sie ein. Regal liest Titel, Bild, Strichcode und Preis von der Seite.")
                }

                if info != nil {
                    Section("Gefunden") {
                        HStack(alignment: .top, spacing: 12) {
                            Group {
                                if let cover, let img = PlatformImage(data: cover) { Image(platform: img).resizable().scaledToFit() }
                                else { RoundedRectangle(cornerRadius: 4).fill(.quaternary).overlay { Image(systemName: "photo").foregroundStyle(.secondary) } }
                            }
                            .frame(width: 90, height: 126)
                            VStack(alignment: .leading, spacing: 8) {
                                TextField("Titel", text: $title, axis: .vertical)
                                TextField("Autor / Interpret", text: $creator)
                                Picker("Art", selection: $kind) {
                                    ForEach(MediaKind.allCases) { Text($0.singular).tag($0) }
                                }
                            }
                        }
                        if let p = info?.price {
                            LabeledContent("Preis auf der Seite", value: p.formatted(.currency(code: "EUR")))
                        }
                        if let code = info?.draft.barcode, !code.isEmpty { LabeledContent("EAN / ISBN", value: code) }
                    }
                    Section {
                        Toggle("Auf die Wunschliste", isOn: $wishlist)
                        if wishlist {
                            TextField("Zielpreis in € (optional)", text: $priceText, prompt: Text("z. B. 12,00"))
                        }
                    } footer: {
                        Text(wishlist ? String(localized: "Der Link bleibt am Artikel gespeichert. Mit „Preis prüfen“ siehst du später, ob der Zielpreis erreicht ist.")
                                      : String(localized: "Der Artikel wird direkt in dein Regal gelegt."))
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Hinzufügen") { save() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(info == nil || title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
        }
        .frame(width: 560, height: 560)
        .task {
            if let info { await apply(info) }
            else if let s = Clipboard.string()?.trimmingCharacters(in: .whitespacesAndNewlines),
                    s.lowercased().hasPrefix("http"), URL(string: s)?.host != nil {
                urlText = s
                await load()
            }
        }
    }

    private func load() async {
        guard let url = URL(string: urlText.trimmingCharacters(in: .whitespaces)), url.host != nil else { return }
        loading = true; error = nil
        defer { loading = false }
        do {
            let page = try await PageImport.fetch(url)
            await apply(page)
        } catch { self.error = error.localizedDescription }
    }

    private func apply(_ page: PageInfo) async {
        let full = page.draft.barcode.isEmpty ? page : await PageImport.enrich(page)
        info = full
        title = full.draft.title
        creator = full.draft.creator
        kind = full.draft.kind
        if let u = full.draft.coverURL { cover = await LookupService().coverData(from: u) }
    }

    private func save() {
        guard var page = info else { return }
        page.draft.title = title.trimmingCharacters(in: .whitespaces)
        page.draft.creator = creator.trimmingCharacters(in: .whitespaces)
        let item = Item.make(from: page.draft, kind: kind, cover: cover.map(CoverImage.optimized))
        item.isWishlist = wishlist
        item.sourceURL = page.url.absoluteString
        item.foundPrice = page.price
        item.foundPriceAt = page.price == nil ? nil : .now
        item.wishPrice = Double(priceText.replacingOccurrences(of: ",", with: "."))
        context.insert(item)
        EasterEggs.added(item)
        try? context.save()
        SpotlightIndexer.index([item])
        dismiss()
    }
}
