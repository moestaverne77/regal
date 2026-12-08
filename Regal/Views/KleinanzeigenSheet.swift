import AppKit
import SwiftUI

/// Bereitet eine Kleinanzeigen-Anzeige vor. Kleinanzeigen bietet Privatleuten keine Schnittstelle zum Einstellen:
/// Regal liefert Titel, Beschreibung, Preis und Cover zum Kopieren, die Anmeldung und das Absenden bleiben bei dir.
struct KleinanzeigenSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: Item
    let suggestedPrice: Double?

    @State private var title = ""
    @State private var text = ""
    @State private var priceText = ""
    @State private var copied: String?

    private static let formURL = URL(string: "https://www.kleinanzeigen.de/p-anzeige-aufgeben.html")!

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CoverView(item: item).frame(width: 40, height: 56)
                VStack(alignment: .leading) {
                    Text("Bei Kleinanzeigen einstellen").font(.headline)
                    Text("Du meldest dich dort selbst an. Regal bereitet alles zum Einfügen vor.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            Divider()
            Form {
                HStack {
                    TextField("Titel", text: $title)
                    copyButton(String(localized: "Titel")) { copy(title, String(localized: "Titel")) }
                }
                HStack {
                    TextField("Preis in €", text: $priceText)
                    copyButton(String(localized: "Preis")) { copy(priceText, String(localized: "Preis")) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Beschreibung")
                        Spacer()
                        copyButton(String(localized: "Beschreibung")) { copy(text, String(localized: "Beschreibung")) }
                    }
                    TextEditor(text: $text)
                        .font(.body).frame(minHeight: 130)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }
                if item.coverData != nil {
                    HStack {
                        Text("Foto")
                        Spacer()
                        Button("Cover kopieren", systemImage: "doc.on.doc") { copyCover() }
                        Button("Cover sichern …", systemImage: "square.and.arrow.down") { saveCover() }
                    }
                }
                Text("**So geht's:** 1) „Kleinanzeigen öffnen“, dort anmelden und eine Kategorie wählen. 2) Titel, Beschreibung und Preis hier kopieren und einfügen. 3) Foto hochladen (die gesicherte Datei) und die Anzeige absenden. Hat der Artikel einen Käufer, trägst du ihn danach in Regal als verkauft ein (Plattform „Kleinanzeigen“).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let copied { Label(String(localized: "\(copied) kopiert"), systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout) }
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Kleinanzeigen öffnen", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(Self.formURL) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 560, height: 600)
        .onAppear {
            title = [item.title, item.creator].filter { !$0.isEmpty }.joined(separator: " – ")
            text = item.saleText.components(separatedBy: "\n").filter { !$0.hasPrefix(String(localized: "Preisvorschlag")) }.joined(separator: "\n")
            if let p = suggestedPrice, p > 0 { priceText = String(format: "%.0f", p.rounded()) }
        }
    }

    private func copyButton(_ what: String, action: @escaping () -> Void) -> some View {
        Button("Kopieren", systemImage: "doc.on.doc", action: action).labelStyle(.titleOnly)
    }

    private func copy(_ s: String, _ name: String) { Clipboard.copy(s); copied = name }

    private func copyCover() {
        guard let d = item.coverData, let img = NSImage(data: d) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
        copied = String(localized: "Cover")
    }

    private func saveCover() {
        guard let d = item.coverData else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = item.title.replacingOccurrences(of: "/", with: "-") + ".jpg"
        panel.begin { r in
            guard r == .OK, let url = panel.url else { return }
            try? d.write(to: url)
        }
    }
}
