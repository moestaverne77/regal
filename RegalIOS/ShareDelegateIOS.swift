import CloudKit
import UIKit

/// Nimmt Einladungen zu freigegebenen Regalen entgegen (Tippen auf den iCloud-Link).
/// iOS meldet sie nur an einen Scene-Delegate, den eine SwiftUI-App erst anmelden muss.
final class ShareAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = ShareSceneDelegate.self
        return config
    }
}

final class ShareSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Regal wurde erst durch den Link gestartet.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata { accept(metadata) }
    }

    /// Regal lief schon.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        accept(metadata)
    }

    private func accept(_ metadata: CKShare.Metadata) {
        Task { @MainActor in await FriendStore.shared.accept(metadata) }
    }
}
