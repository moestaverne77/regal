import SwiftData
import SwiftUI

@main
struct RegalIOSApp: App {
    @UIApplicationDelegateAdaptor(ShareAppDelegate.self) private var shareDelegate

    init() { SyncMonitor.shared.start() }

    var body: some Scene {
        WindowGroup {
            IOSRootView()
        }
        .modelContainer(IOSStore.container)
    }
}

/// SwiftData-Speicher mit iCloud-Synchronisierung (privater CloudKit-Container, derselbe wie am Mac).
enum IOSStore {
    static let container: ModelContainer = {
        let schema = Schema([Item.self, Loan.self, ValueSnapshot.self, SmartShelf.self])
        var failure: String?
        do {
            let c = try ModelContainer(for: schema, configurations: ModelConfiguration(cloudKitDatabase: .automatic))
            SyncMonitor.reportStore(cloudRequested: true, failure: nil)
            return c
        } catch {
            failure = error.localizedDescription
        }
        // Ohne iCloud-Konto: lokal weiterarbeiten.
        SyncMonitor.reportStore(cloudRequested: true, failure: failure)
        return try! ModelContainer(for: schema, configurations: ModelConfiguration(cloudKitDatabase: .none))
    }()
}

struct IOSRootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @State private var selection: IOSFilter? = .all
    @State private var column: NavigationSplitViewColumn = .detail

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            IOSSidebarView(selection: $selection, items: items)
        } detail: {
            NavigationStack {
                IOSDetailView(filter: selection ?? .all)
                    .navigationDestination(for: Item.self) { ItemDetailView(item: $0) }
            }
            .id(selection)
        }
        .donationPrompts()
        .acceptsBackupFiles()
        .modifier(SharingHost())
        .onChange(of: FriendStore.shared.openRequest, initial: true) { _, n in
            if n > 0 { selection = .friends; column = .detail }
        }
        .task { ClickLog.shared.install() }
        .task {
            Item.normalizeBarcodes(in: context)
            Dedup.run(context)
            Reminders.resync(items)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { SyncMonitor.shared.refreshAccount(); ClickLog.shared.install() }
        }
    }
}
