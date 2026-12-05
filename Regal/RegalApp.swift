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
        CommandGroup(after: .appInfo) {
            Button("Nach Updates suchen …") { Task { await UpdateChecker.shared.check(silent: false) } }
        }
    }
}

struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Regal Hilfe") { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
            Divider()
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
    var body: some Scene {
        WindowGroup("Regal") {
            RootView()
                .frame(minWidth: 980, minHeight: 520)
        }
        .modelContainer(Store.container)
        .commands {
            AddItemCommands()
            SidebarCommands()
            InspectorCommands()
            ToolbarCommands()
            AppMenuCommands()
            HelpCommands()
        }

        Window("Regal Hilfe", id: "help") {
            HelpView()
        }
        .defaultSize(width: 860, height: 560)
        .windowResizability(.contentMinSize)

        Window("Einstellungen", id: "settings") {
            SettingsView()
                .modelContainer(Store.container)
        }
        .defaultSize(width: 520, height: 720)
        .windowResizability(.contentMinSize)
    }
}
