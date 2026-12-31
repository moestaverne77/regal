import Foundation

/// Unterscheidet den Mac-App-Store-Build vom Direktvertrieb (GitHub).
/// Im Store-Build (Konfiguration „Release-AppStore“, Schalter APPSTORE) gibt es keinen eigenen Updater
/// und keine Spendenlinks, weil die Store-Regeln beides nicht erlauben.
enum Distribution {
    static let isAppStore: Bool = {
        #if APPSTORE
        true
        #elseif DEBUG
        // Zum Testen des Store-Verhaltens (Trinkgeld, kein Updater): Schema „Regal-AppStore“ starten.
        UserDefaults.standard.bool(forKey: "forceAppStore")
        #else
        // Sicherheitsnetz: Aus dem Store oder TestFlight geladene Apps tragen eine Quittung, auch wenn sie versehentlich
        // mit der falschen Konfiguration gebaut wurden.
        FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appendingPathComponent("Contents/_MASReceipt/receipt").path)
        #endif
    }()
}
