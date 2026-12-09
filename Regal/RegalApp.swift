import SwiftData
import SwiftUI

struct AddItemActionKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var addItem: (() -> Void)? {
        get { self[AddItemActionKey.self] }
        set { self[AddItemActionKey.self] = newValue }
    }
}

struct BatchScanActionKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var batchScan: (() -> Void)? {
        get { self[BatchScanActionKey.self] }
        set { self[BatchScanActionKey.self] = newValue }
    }
}

struct SelectAllItemsKey: FocusedValueKey { typealias Value = () -> Void }
struct ToggleInfoKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var selectAllItems: (() -> Void)? {
        get { self[SelectAllItemsKey.self] }
        set { self[SelectAllItemsKey.self] = newValue }
    }
    var toggleInfo: (() -> Void)? {
        get { self[ToggleInfoKey.self] }
        set { self[ToggleInfoKey.self] = newValue }
    }
}

/// Fensterweite Befehle, die unabhängig davon gelten, wo gerade der Fokus liegt.
struct ItemViewCommands: Commands {
    @FocusedValue(\.selectAllItems) private var selectAll
    @FocusedValue(\.toggleInfo) private var toggleInfo
    @AppStorage("coverShowFull") private var coverShowFull = true
    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Alle Artikel auswählen") { selectAll?() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(selectAll == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("Informationen ein-/ausblenden") { toggleInfo?() }
                .keyboardShortcut("i", modifiers: [.command, .control])
                .disabled(toggleInfo == nil)
        }
        // Vor die Symbolleisten-Einträge, damit der vom System ans Ende gesetzte „Vollbildmodus“ nicht flackert.
        CommandGroup(before: .toolbar) {
            Toggle("Cover vollständig zeigen", isOn: $coverShowFull)
            Divider()
        }
    }
}

struct AddItemCommands: Commands {
    @FocusedValue(\.addItem) private var addItem
    @FocusedValue(\.batchScan) private var batchScan
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Eintrag …") { addItem?() }
                .keyboardShortcut("n")
                .disabled(addItem == nil)
            Button("Serien-Scan …") { batchScan?() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(batchScan == nil)
        }
    }
}

struct AppMenuCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        // Die Einstellungen sind ein normales Fenster (nicht die Settings-Szene), damit sie in der Größe änderbar sind.
        CommandGroup(replacing: .appSettings) {
            Button("Einstellungen …") { openWindow(id: "settings") }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .appInfo) {
            Button("Über Regal") {
                let credits = NSMutableAttributedString(
                    string: String(localized: "Entwickelt von \(Support.author)\n\(Support.repositoryURL.absoluteString)"),
                    attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
                let para = NSMutableParagraphStyle(); para.alignment = .center
                credits.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: credits.length))
                NSApp.orderFrontStandardAboutPanel(options: [
                    .credits: credits,
                    NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "© 2026 \(Support.author)",
                ])
            }
        }
        CommandGroup(after: .appInfo) {
            if !Distribution.isAppStore {
                Button("Nach Updates suchen …") { Task { await UpdateChecker.shared.check(silent: false) } }
            }
        }
    }
}

struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Regal Hilfe") { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
            Button("Einrichtungsassistent …") { openWindow(id: "setup") }
            Divider()
            Link("Feedback senden …", destination: Support.feedbackURL)
            Link("Fehler melden …", destination: Support.issuesURL)
            Link("Projektseite auf GitHub", destination: Support.repositoryURL)
            Link("Impressum", destination: Support.impressumURL)
            if !Support.links.isEmpty {
                Divider()
                ForEach(Support.links) { link in
                    Link(destination: link.url) { Label("Regal unterstützen – \(link.name)", systemImage: link.symbol) }
                }
            }
        }
    }
}

@main
struct RegalApp: App {
    init() {
        SyncMonitor.shared.start()
        // Regal braucht keine Fenster-Tabs; so fehlen im Fenster-Menü die Tab-Einträge immer.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        WindowGroup("Regal") {
            RootView()
                .frame(minWidth: 980, minHeight: 520)
        }
        .modelContainer(Store.container)
        .commands {
            AddItemCommands()
            SidebarCommands()
            ItemViewCommands()
            ToolbarCommands()
            AppMenuCommands()
            HelpCommands()
        }

        Window(String(localized: "Regal Hilfe"), id: "help") {
            HelpView()
        }
        .defaultSize(width: 860, height: 560)
        .windowResizability(.contentMinSize)

        Window(String(localized: "Einrichtungsassistent"), id: "setup") {
            SetupAssistantView()
        }
        .defaultSize(width: 760, height: 760)
        .windowResizability(.contentMinSize)

        Window(String(localized: "Einstellungen"), id: "settings") {
            SettingsView()
                .modelContainer(Store.container)
        }
        .defaultSize(width: 520, height: 720)
        .windowResizability(.contentMinSize)
    }
}
