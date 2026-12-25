import AppKit
import CloudKit

/// Nimmt Einladungen zu freigegebenen Regalen entgegen (Klick auf den iCloud-Link).
final class ShareAppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in await FriendStore.shared.accept(metadata) }
    }
}
