import SwiftUI
import UIKit

/// Verkaufs-Assistent: bereitet das Inserat vor, kopiert den Text und öffnet die Verkaufsseiten.
struct IOSListingSheet: View {
    @Bindable var item: Item
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var draft: ListingDraft
    @State private var priceField: String
    @State private var flaws: Set<String>
    @State private var flawNote: String
    @State private var copied: String?

    init(item: Item) {
        self.item = item
        let d = ListingBuilder.draft(for: item, price: nil)
        _draft = State(initialValue: d)
        _flaws = State(initialValue: ListingMemory.initialFlaws(for: item))
        _flawNote = State(initialValue: item.saleNote)
        _priceField = State(initialValue: d.price > 0 ? String(format: "%.2f", d.price).replacingOccurrences(of: ".", with: ",") : "")
    }

    private var price: Double { Double(priceField.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var current: ListingDraft {
        var d = draft
        d.price = price
        let list = ListingBuilder.flawOptions(for: item.kind).filter { flaws.contains($0) }
        var parts = list.map { String(localized: String.LocalizationValue($0)) + "." }
        let note = flawNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { parts.append(note) }
        d.details = parts.isEmpty ? "" : String(localized: "Zustand im Detail: ") + parts.joined(separator: " ")
        return d
    }

    private var targets: [(name: String, symbol: String, hint: String, url: URL, barcode: Bool)] {
        var t: [(name: String, symbol: String, hint: String, url: URL, barcode: Bool)] = []
        func add(_ n: String, _ s: String, _ h: String, _ u: String, barcode: Bool = false) {
            if let url = URL(string: u) { t.append((n, s, h, url, barcode)) }
        }
        add(String(localized: "Kleinanzeigen"), "megaphone", String(localized: "Anzeige aufgeben"), "https://www.kleinanzeigen.de/p-anzeige-aufgeben.html")
        add("eBay", "cart", String(localized: "Verkaufen"), "https://www.ebay.de/sl/prelist/suggest")
        if let id = item.discogsID { add("Discogs", "opticaldisc", String(localized: "Eintrag erstellen"), "https://www.discogs.com/sell/post/\(id)") }
        if item.kind == .book { add("Booklooker", "books.vertical", String(localized: "Anmelden und einstellen"), "https://www.booklooker.de/") }
        if [.book, .cd, .lp, .dvd, .bluray, .game].contains(item.kind) {
            add("rebuy", "shippingbox", String(localized: "Ankauf, Strichcode"), "https://www.rebuy.de/verkaufen", barcode: true)
            add("momox", "shippingbox", String(localized: "Ankauf, Strichcode"), "https://www.momox.de/verkaufen/", barcode: true)
        }
        return t
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Inserat") {
                    TextField("Titel", text: $draft.title)
                    TextField("Preis in €", text: $priceField).keyboardType(.decimalPad)
                    Picker("Zustand", selection: $draft.condition) {
                        ForEach(Condition.allCases.filter { $0 != .unknown }) { Text($0.label).tag($0) }
                    }
                    TextEditor(text: $draft.description).frame(minHeight: 160)
                }

                Section {
                    ForEach(ListingBuilder.flawOptions(for: item.kind), id: \.self) { f in
                        Toggle(LocalizedStringKey(f), isOn: Binding(get: { flaws.contains(f) },
                                                                    set: { if $0 { flaws.insert(f) } else { flaws.remove(f) } }))
                    }
                    TextField("Weitere Hinweise oder Mängel", text: $flawNote, axis: .vertical).lineLimit(1...3)
                } header: {
                    Text("Zustand im Detail")
                } footer: {
                    Text("Ehrliche Angaben vermeiden Rückfragen und Rückgaben. Die Auswahl wird an die Beschreibung angehängt.")
                }

                Section("Kopieren und teilen") {
                    Button("Alles kopieren", systemImage: "doc.on.doc") { copy(current.clipboardText, String(localized: "Alles kopiert")) }
                    Button("Titel kopieren") { copy(draft.title, String(localized: "Titel kopiert")) }
                    Button("Beschreibung kopieren") { copy(current.fullDescription, String(localized: "Beschreibung kopiert")) }
                    Button("Preis kopieren") { copy(current.priceText, String(localized: "Preis kopiert")) }
                    ShareLink(item: current.clipboardText) { Label("Text teilen …", systemImage: "square.and.arrow.up") }
                    if let data = item.coverData, let image = UIImage(data: data) {
                        ShareLink(item: Image(uiImage: image), preview: SharePreview(item.title, image: Image(uiImage: image))) {
                            Label("Cover teilen …", systemImage: "photo.on.rectangle")
                        }
                    }
                    if let copied { Text(copied).font(.caption).foregroundStyle(.green) }
                }

                Section {
                    ForEach(targets, id: \.name) { t in
                        Button {
                            if t.barcode, !item.barcode.isEmpty { copy(item.barcode, String(localized: "Strichcode kopiert")) }
                            else { copy(current.clipboardText, String(localized: "Text kopiert")) }
                            openURL(t.url)
                        } label: {
                            HStack {
                                Label(t.name, systemImage: t.symbol)
                                Spacer()
                                Text(t.hint).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Seite öffnen")
                } footer: {
                    Text("Der fertige Text liegt dabei schon in der Zwischenablage: auf der Seite nur noch einfügen. Bei rebuy und momox liegt der Strichcode in der Zwischenablage.")
                }

                Section("Preise vergleichen") {
                    ForEach(SellLinks.all(for: item)) { link in
                        Button { openURL(link.url) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(link.name, systemImage: link.symbol)
                                Text(link.note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Inserat vorbereiten")
            .onChange(of: draft.condition) { old, new in
                draft.description = ListingBuilder.updateCondition(in: draft.description, from: old, to: new)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        item.saleFlawsRaw = flaws.sorted().joined(separator: "|")
                        ListingMemory.remember(flaws)
                        item.saleNote = flawNote
                        dismiss()
                    }
                }
            }
        }
    }

    private func copy(_ text: String, _ message: String) {
        Clipboard.copy(text)
        copied = message
    }
}
