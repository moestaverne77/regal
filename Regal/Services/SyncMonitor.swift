import CoreData
import Security
import SwiftUI

/// Beobachtet die iCloud-Synchronisierung (SwiftData nutzt dafür intern NSPersistentCloudKitContainer)
/// und stellt den Zustand für eine Statusleiste bereit.
///
/// Hinweis: iCloud verrät nicht, wie viele Datensätze noch ausstehen. Angezeigt werden deshalb der Zustand
/// (lädt aus iCloud / sendet an iCloud / fertig / Fehler) und die Zahl der lokalen Artikel, die beim ersten
/// Abgleich sichtbar wächst.
struct SyncLogEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var kind: String       // "import", "export", "setup"
    var ok: Bool
    var message: String?
}

@MainActor
final class SyncMonitor: ObservableObject {
    static let shared = SyncMonitor()

    /// Wird beim Anlegen des Speichers gesetzt: Wurde iCloud verlangt, und wenn ja, ist es gescheitert?
    nonisolated(unsafe) static var cloudRequested = false
    nonisolated(unsafe) static var storeFailure: String?
    /// Hat dieser Build die iCloud-/Push-Berechtigung? (nur macOS prüfbar; auf iOS nil)
    static var entitlementStatus: (icloud: Bool, push: Bool)? {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        func has(_ key: String) -> Bool { SecTaskCopyValueForEntitlement(task, key as CFString, nil) != nil }
        return (has("com.apple.developer.icloud-services"), has("com.apple.developer.aps-environment"))
        #else
        return nil
        #endif
    }

    nonisolated static func reportStore(cloudRequested: Bool, failure: String?) {
        self.cloudRequested = cloudRequested
        self.storeFailure = failure
    }

    enum Phase { case idle, syncing, done, failed }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var activity = ""            // z. B. „Lade aus iCloud …“
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var accountAvailable = FileManager.default.ubiquityIdentityToken != nil
    @Published private(set) var log: [SyncLogEntry] = []
    private static let logKey = "cloudSyncLog"

    private var running: [UUID: NSPersistentCloudKitContainer.EventType] = [:]
    private var started = false
    private static let lastSyncKey = "lastCloudSync"

    func start() {
        guard !started else { return }
        started = true
        if let t = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date { lastSync = t }
        if let d = UserDefaults.standard.data(forKey: Self.logKey),
           let l = try? JSONDecoder().decode([SyncLogEntry].self, from: d) { log = l }
        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let id = event.identifier, type = event.type, end = event.endDate
            let ok = event.succeeded, message = event.error?.localizedDescription
            MainActor.assumeIsolated { self?.handle(id: id, type: type, end: end, ok: ok, message: message) }
        }
    }

    func refreshAccount() {
        accountAvailable = FileManager.default.ubiquityIdentityToken != nil
    }

    private static func name(of type: NSPersistentCloudKitContainer.EventType) -> String {
        switch type {
        case .import: "import"
        case .export: "export"
        default: "setup"
        }
    }

    private func record(_ entry: SyncLogEntry) {
        log.insert(entry, at: 0)
        if log.count > 100 { log.removeLast(log.count - 100) }
        persistLog()
    }

    private func persistLog() {
        if let d = try? JSONEncoder().encode(log) { UserDefaults.standard.set(d, forKey: Self.logKey) }
    }

    func clearLog() {
        log = []
        persistLog()
    }

    private func handle(id: UUID, type: NSPersistentCloudKitContainer.EventType, end: Date?, ok: Bool, message: String?) {
        refreshAccount()
        if let end {
            running[id] = nil
            record(SyncLogEntry(date: end, kind: Self.name(of: type), ok: ok, message: message))
            if ok {
                lastSync = end
                lastError = nil
                UserDefaults.standard.set(end, forKey: Self.lastSyncKey)
            } else if let message {
                lastError = message
            }
        } else {
            running[id] = type
        }
        if !running.isEmpty {
            phase = .syncing
            let types = Set(running.values)
            activity = types.contains(.import) ? String(localized: "Lade aus iCloud …")
                : types.contains(.export) ? String(localized: "Sende an iCloud …")
                : String(localized: "Richte iCloud ein …")
        } else if lastError != nil {
            phase = .failed
        } else {
            phase = lastSync == nil ? .idle : .done
        }
    }
}

/// Schmale Statusleiste: Zustand der iCloud-Synchronisierung und Zahl der lokalen Artikel.
struct SyncStatusBar: View {
    @ObservedObject private var monitor = SyncMonitor.shared
    @State private var showHistory = false
    var itemCount: Int

    var body: some View {
        Button { showHistory = true } label: {
            HStack(spacing: 8) {
                icon
                text
                Spacer(minLength: 8)
                Text("\(itemCount) Artikel").foregroundStyle(.secondary)
                Image(systemName: "chevron.up").font(.caption2).foregroundStyle(.tertiary)
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.bar)
        #if os(iOS)
        .sheet(isPresented: $showHistory) {
            NavigationStack {
                ScrollView { SyncHistoryView(itemCount: itemCount) }
                    .navigationTitle("iCloud")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { showHistory = false }
                        }
                    }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        #else
        .popover(isPresented: $showHistory) { SyncHistoryView(itemCount: itemCount) }
        #endif
    }

    @ViewBuilder private var icon: some View {
        if SyncMonitor.storeFailure != nil || SyncMonitor.entitlementStatus?.icloud == false {
            Image(systemName: "exclamationmark.icloud").foregroundStyle(.red)
        } else if !monitor.accountAvailable {
            Image(systemName: "icloud.slash").foregroundStyle(.orange)
        } else {
            switch monitor.phase {
            case .syncing: ProgressView().controlSize(.mini)
            case .done: Image(systemName: "checkmark.icloud").foregroundStyle(.green)
            case .failed: Image(systemName: "exclamationmark.icloud").foregroundStyle(.red)
            case .idle: Image(systemName: "icloud").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var text: some View {
        if SyncMonitor.entitlementStatus?.icloud == false {
            Text("Dieser Build hat keine iCloud-Berechtigung")
        } else if SyncMonitor.storeFailure != nil {
            Text("iCloud nicht aktiv – Details im Verlauf")
        } else if !monitor.accountAvailable {
            Text("iCloud nicht verfügbar – bitte bei iCloud anmelden")
        } else {
            switch monitor.phase {
            case .syncing: Text(monitor.activity)
            case .done:
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(doneText)
                }
            case .failed: Text(monitor.lastError ?? String(localized: "Synchronisierung fehlgeschlagen")).lineLimit(1)
            case .idle: Text("iCloud: warte auf Abgleich …")
            }
        }
    }

    private var doneText: String {
        guard let t = monitor.lastSync else { return "" }
        return String(localized: "iCloud: synchronisiert \(t.formatted(.relative(presentation: .named)))")
    }
}

extension View {
    /// Blendet unten die iCloud-Statusleiste ein.
    func syncStatusBar(show: Bool, itemCount: Int) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if show { SyncStatusBar(itemCount: itemCount) }
        }
    }
}

/// Verlauf der letzten iCloud-Vorgänge (Einrichtung, Laden, Senden) mit Zeit und Ergebnis.
struct SyncHistoryView: View {
    @ObservedObject private var monitor = SyncMonitor.shared
    var itemCount: Int
    private func title(_ kind: String) -> String {
        switch kind {
        case "import": String(localized: "Aus iCloud geladen")
        case "export": String(localized: "An iCloud gesendet")
        default: String(localized: "iCloud eingerichtet")
        }
    }

    private var failures: [SyncLogEntry] { monitor.log.filter { !$0.ok } }

    /// Nur Fehler werden einzeln aufgelistet; war der letzte Abgleich erfolgreich, genügt ein grüner Haken.
    private var logRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            if monitor.phase == .done, let t = monitor.lastSync {
                Label("Letzter Abgleich erfolgreich · \(t.formatted(date: .abbreviated, time: .shortened))", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            }
            ForEach(failures) { e in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(Color.red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title(e.kind)).font(.caption)
                        if let m = e.message { Text(m).font(.caption2).foregroundStyle(.red).lineLimit(3) }
                    }
                    Spacer(minLength: 8)
                    Text(e.date.formatted(date: .abbreviated, time: .standard))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Verlauf der iCloud-Synchronisierung").font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Lokale Artikel", value: "\(itemCount)")
                LabeledContent("iCloud-Konto", value: monitor.accountAvailable ? String(localized: "angemeldet") : String(localized: "nicht angemeldet"))
                LabeledContent("Speicher", value: SyncMonitor.storeFailure != nil ? String(localized: "nur lokal")
                    : SyncMonitor.cloudRequested ? String(localized: "iCloud (CloudKit)") : String(localized: "iCloud aus"))
            }
            .font(.caption)
            if let ent = SyncMonitor.entitlementStatus {
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent("iCloud-Berechtigung", value: ent.icloud ? String(localized: "vorhanden") : String(localized: "fehlt"))
                    LabeledContent("Push-Berechtigung", value: ent.push ? String(localized: "vorhanden") : String(localized: "fehlt"))
                }
                .font(.caption)
                if !ent.icloud {
                    Text("Dieser Build ist nicht für iCloud signiert. Starte Regal aus Xcode mit dem Schema „Regal“ (Debug) oder verwende die App-Store-Version.")
                        .font(.caption).foregroundStyle(.red)
                }
            }
            if let f = SyncMonitor.storeFailure {
                Text("CloudKit konnte nicht gestartet werden: \(f)").font(.caption).foregroundStyle(.red)
            }
            Divider()
            if monitor.log.isEmpty && monitor.phase != .done {
                Text("Noch keine Vorgänge seit dem Start. Der erste Abgleich kann einige Minuten dauern.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                #if os(iOS)
                logRows
                #else
                ScrollView { logRows }.frame(maxHeight: 260)
                #endif
                if !failures.isEmpty { Button("Fehler löschen", role: .destructive) { monitor.clearLog() }.font(.caption) }
            }
        }
        .padding(14)
        #if os(macOS)
        .frame(minWidth: 340, idealWidth: 380)
        #else
        .frame(maxWidth: .infinity, alignment: .leading)
        #endif
    }
}
