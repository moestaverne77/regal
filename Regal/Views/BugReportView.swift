import SwiftUI

/// Fehler melden: Beschreibung, dazu (abwählbar) Bild des Fensters, letzte Schritte und Einstellungen.
/// Alles, was gesendet wird, ist vorher sichtbar.
struct BugReportView: View {
    var onDone: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @Environment(\.dismissWindow) private var dismissWindow
    #endif
    private func close() {
        onDone()
        #if os(macOS)
        dismissWindow(id: "bugreport")      // Ein Fenster der App wird mit dismiss() nicht geschlossen
        #else
        dismiss()
        #endif
    }
    @State private var text = ""
    @State private var includeScreenshot = true
    @State private var includeClicks = true
    @State private var includeSettings = true
    @State private var sending = false
    @State private var message: String?
    @State private var failed = false
    @State private var sent = false
    @State private var showDone = false
    @State private var doneText = ""
    @State private var screenshot = BugReport.screenshot
    @State private var clicks = BugReport.clicksText()
    @State private var settings = BugReport.settingsText()

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 110)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Was ist passiert? Was hast du erwartet?")
                                .foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
            } header: { Text("Beschreibung") }

            Section {
                if let data = screenshot, let image = PlatformImage(data: data) {
                    Toggle("Bild des Programmfensters mitsenden", isOn: $includeScreenshot)
                    if includeScreenshot {
                        Image(platform: image).resizable().scaledToFit().frame(maxHeight: 170)
                            .clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                    }
                }
                if screenshot == nil {
                    Text("Kein Fensterbild: \(BugReport.screenshotNote.isEmpty ? String(localized: "nicht aufgenommen") : BugReport.screenshotNote)")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let data = screenshot, PlatformImage(data: data) == nil {
                    Text("Kein Fensterbild: Aufnahme nicht lesbar (\(data.count / 1024) KB)").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Letzte Schritte mitsenden", isOn: $includeClicks)
                if includeClicks { Text(clicks).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled) }
                Toggle("Einstellungen und eingeblendete Kategorien mitsenden", isOn: $includeSettings)
                if includeSettings { Text(settings).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled) }
            } header: { Text("Das wird mitgesendet") } footer: {
                Text("Nie dabei: Zugangsdaten, Titel deiner Sammlung und Texteingaben. Der Bericht landet als Eintrag auf GitHub, der Entwickler wird benachrichtigt. Das Bild zeigt das Fenster, wie du es gerade siehst: Prüfe es vorher.")
            }

            if let message {
                Section { Text(message).foregroundStyle(failed ? .red : .green) }
            }
            Section {
                HStack {
                    Button("Schließen", role: .cancel) { close() }
                    Spacer()
                    if sending { ProgressView().controlSize(.small) }
                    Button("Senden") { Task { await send() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(sending || sent || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .alert("Fehlerbericht gesendet", isPresented: $showDone) {
            Button("OK") { close() }
        } message: { Text(doneText) }
        .onChange(of: text) { _, _ in if sent { sent = false; message = nil } }   // neuer Text: weiterer Bericht möglich
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .bugReportOpened)) { _ in
            screenshot = BugReport.screenshot; clicks = BugReport.clicksText(); settings = BugReport.settingsText(); includeScreenshot = true
            if sent { text = ""; sent = false; message = nil }
        }
        .onAppear { clicks = BugReport.clicksText(); settings = BugReport.settingsText(); screenshot = BugReport.screenshot }
    }

    private func send() async {
        sending = true; failed = false; message = nil
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let title = "Fehlerbericht: " + String(first.prefix(70))
        let body = BugReport.body(description: text, clicks: includeClicks, settings: includeSettings)
        do {
            switch try await BugReport.send(title: title, body: body, screenshot: includeScreenshot ? screenshot : nil) {
            case .sent(let n):
                sent = true
                message = n.isEmpty ? String(localized: "Danke! Der Bericht ist angekommen.") : String(localized: "Danke! Der Bericht ist angekommen (\(n)).")
                doneText = n.isEmpty ? String(localized: "Dein Fehlerbericht ist angekommen. Vielen Dank!")
                                     : String(localized: "Dein Fehlerbericht ist als \(n) eingegangen. Vielen Dank!")
            case .openedBrowser:
                sent = true
                message = String(localized: "GitHub wurde geöffnet. Das Bild liegt in der Zwischenablage: im Formular einfügen und absenden.")
                doneText = message ?? ""
            }
        } catch {
            failed = true
            message = error.localizedDescription
        }
        sending = false
        if sent && !failed { showDone = true }
    }
}
