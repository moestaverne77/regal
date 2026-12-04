import SwiftData
import SwiftUI

struct AddItemActionKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var addItem: (() -> Void)? {
        get { self[AddItemActionKey.self] }
        set { self[AddItemActionKey.self] = newValue }
    }
}

struct AddItemCommands: Commands {
    @FocusedValue(\.addItem) private var addItem
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Eintrag …") { addItem?() }
                .keyboardShortcut("n")
                .disabled(addItem == nil)
        }
    }
}

@main
struct RegalApp: App {
    var body: some Scene {
        WindowGroup("Regal") {
            RootView()
                .frame(minWidth: 820, minHeight: 520)
        }
        .modelContainer(Store.container)
        .commands {
            AddItemCommands()
            SidebarCommands()
            InspectorCommands()
            ToolbarCommands()
        }

        Settings { SettingsView() }
    }
}
