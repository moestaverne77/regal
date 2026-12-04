import SwiftUI

@main
struct RegalScannerApp: App {
    @StateObject private var link = MacLink()
    var body: some Scene {
        WindowGroup { ScannerScreen().environmentObject(link) }
    }
}
