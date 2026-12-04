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
            CommandGroup(after: .help) {
                if !Support.links.isEmpty {
                    Divider()
                    Menu("Regal unterstützen") {
                        ForEach(Support.links) { link in
                            Link(destination: link.url) { Label(link.name, systemImage: link.symbol) }
                        }
                    }
                }
            }
        }

        Settings {
            SettingsView()
                .modelContainer(Store.container)
        }
    }
}
