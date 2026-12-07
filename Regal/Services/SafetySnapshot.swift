import Foundation

/// Automatische Sicherungspunkte vor Massenänderungen (Markierungen entfernen, mehrere Artikel in den Papierkorb …).
/// Liegen lokal im Programmordner der App, ohne Cover (klein), und die letzten 10 bleiben erhalten.
enum SafetySnapshot {
    static let keep = 10
    private static let prefix = "Sicherungspunkt-"

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Regal/Sicherungspunkte", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Schreibt einen Sicherungspunkt mit dem aktuellen Bestand. `reason` steht im Dateinamen.
    @MainActor
    static func take(_ items: [Item], reason: String) {
        guard !items.isEmpty, let data = try? Backup.exportJSON(items, covers: false) else { return }
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted).dateSeparator(.dashed))
        let safe = reason.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        try? data.write(to: folder.appendingPathComponent("\(prefix)\(stamp)-\(safe).json"), options: .atomic)
        let files = list()
        files.dropFirst(keep).forEach { try? FileManager.default.removeItem(at: $0) }
    }

    /// Neueste zuerst.
    static func list() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Stellt „Zu verkaufen“ aus dem Sicherungspunkt wieder her. Liefert die Zahl der wieder markierten Artikel.
    @MainActor
    static func restoreSaleMarks(from url: URL, items: [Item]) -> Int {
        guard let data = try? Data(contentsOf: url) else { return 0 }
        return Backup.restoreSaleMarks(data, existing: items)
    }
}
