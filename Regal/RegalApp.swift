import SwiftData
import SwiftUI

/// Ein einziges, stabiles Objekt für alle Menübefehle des Fensters. Zeigt das Fenster bei jeder Änderung neue Closures,
/// baut macOS das Menü ständig neu auf (Einträge flackern); ein gleichbleibendes Objekt vermeidet das.
final class MenuActions {
    var addItem: () -> Void = {}
    var batchScan: () -> Void = {}
    var selectAll: () -> Void = {}
    var toggleInfo: () -> Void = {}
}
struct MenuActionsKey: FocusedValueKey { typealias Value = MenuActions }
extension FocusedValues {
    var menuActions: MenuActions? {
        get { self[MenuActionsKey.self] }
        set { self[MenuActionsKey.self] = newValue }
    }
}

/// Fensterweite Befehle, die unabhängig davon gelten, wo gerade der Fokus liegt.
struct ItemViewCommands: Commands {
    @FocusedValue(\.menuActions) private var actions
    @AppStorage("coverShowFull") private var coverShowFull = true
    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Alle Artikel auswählen") { actions?.selectAll() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(actions == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("Informationen ein-/ausblenden") { actions?.toggleInfo() }
                .keyboardShortcut("i", modifiers: [.command, .control])
                .disabled(actions == nil)
        }
        // Vor die Symbolleisten-Einträge, damit der vom System ans Ende gesetzte „Vollbildmodus“ nicht flackert.
        CommandGroup(before: .toolbar) {
            Toggle("Cover vollständig zeigen", isOn: $coverShowFull)
            Divider()
        }
    }
}

struct AddItemCommands: Commands {
    @FocusedValue(\.menuActions) private var actions
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Eintrag …") { actions?.addItem() }
                .keyboardShortcut("n")
                .disabled(actions == nil)
            Button("Serien-Scan …") { actions?.batchScan() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(actions == nil)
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

/// Fenster-Menü: Hauptfenster wieder öffnen, nachdem es geschlossen wurde (App-Store-Richtlinie 4).
struct MainWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(before: .windowList) {
            Button("Regal-Hauptfenster") { MainWindow.show(openWindow: openWindow) }
                .keyboardShortcut("0", modifiers: .command)
            Divider()
        }
    }
}

enum MainWindow {
    /// Holt das vorhandene Hauptfenster nach vorn oder öffnet es neu, wenn es geschlossen wurde.
    @MainActor static func show(openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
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
            Button("Fehler melden …") { BugReport.captureScreenshot(); openWindow(id: "bugreport") }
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
        ClickLog.shared.install()
        // Regal braucht keine Fenster-Tabs; so fehlen im Fenster-Menü die Tab-Einträge immer.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        WindowGroup("Regal", id: "main") {
            RootView()
                .frame(minWidth: 1140, minHeight: 520)
        }
        .modelContainer(Store.container)
        .commands {
            AddItemCommands()
            SidebarCommands()
            ItemViewCommands()
            ToolbarCommands()
            AppMenuCommands()
            MainWindowCommands()
            HelpCommands()
        }

        Window(String(localized: "Regal Hilfe"), id: "help") {
            HelpView()
        }
        .defaultSize(width: 860, height: 560)
        .windowResizability(.contentMinSize)

        Window(String(localized: "Fehler melden"), id: "bugreport") {
            BugReportView()
        }
        .defaultSize(width: 520, height: 640)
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
