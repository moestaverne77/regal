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
        false
        #endif
    }()
}
