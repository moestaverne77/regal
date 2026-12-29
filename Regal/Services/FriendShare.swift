import CloudKit
import CryptoKit
import SwiftData
import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Freigabe der Sammlung über iCloud.
///
/// SwiftData kann selbst nichts freigeben. Regal schreibt deshalb eine Kopie der freigegebenen Artikel (ohne private
/// Angaben) in eine eigene Zone der privaten iCloud-Datenbank und gibt diese Zone als Ganzes nur zum Lesen frei.
/// Die eigentliche Datenbank bleibt davon unberührt.
@MainActor
enum FriendCloud {
    nonisolated static let containerID = "iCloud.de.moestaverne.Regal"
    nonisolated static let zoneName = "RegalFreunde"
    nonisolated static let recordType = "SharedItem"

    /// Ohne iCloud-Berechtigung (GitHub-Version für den Mac) würde schon das Anlegen des Containers die App beenden.
    static var isEntitled: Bool { SyncMonitor.entitlementStatus?.icloud ?? true }
    static var container: CKContainer { CKContainer(identifier: containerID) }

    /// Grund, warum das Teilen gerade nicht geht, sonst nil.
    static func unavailableReason() async -> String? {
        guard isEntitled else {
            return String(localized: "Teilen über iCloud gibt es nur in der App-Store-Version von Regal.")
        }
        do {
            if try await container.accountStatus() == .available { return nil }
            return String(localized: "Melde dich in den Systemeinstellungen bei iCloud an, um Regale zu teilen.")
        } catch { return message(error) }
    }

    nonisolated static func message(_ error: Error) -> String {
        guard let e = error as? CKError else { return error.localizedDescription }
        switch e.code {
        case .notAuthenticated: return String(localized: "Melde dich in den Systemeinstellungen bei iCloud an, um Regale zu teilen.")
        case .networkUnavailable, .networkFailure: return String(localized: "Keine Verbindung zu iCloud.")
        case .quotaExceeded: return String(localized: "Dein iCloud-Speicher ist voll.")
        default: return e.localizedDescription
        }
    }

    /// iCloud bittet bei vielen Anfragen um eine Pause; dann warten und noch einmal versuchen.
    static func retrying<T>(_ work: () async throws -> T) async throws -> T {
        for _ in 0..<3 {
            do { return try await work() } catch let e as CKError {
                guard let wait = e.retryAfterSeconds, wait <= 60 else { throw e }
                try await Task.sleep(for: .seconds(wait + 0.5))
            }
        }
        return try await work()
    }
}

/// Was freigegeben wird: alles oder ausgewählte Arten und eigene Regale.
struct FriendScope: Codable, Equatable, Sendable {
    var everything = true
    var kinds: Set<String> = []
    var shelves: Set<String> = []
    var isEmpty: Bool { !everything && kinds.isEmpty && shelves.isEmpty }
}

/// Der Name, unter dem Freunde ein Regal sehen, steht im Titel der Freigabe („Moritz – Regal“). iCloud liefert den
/// Namen des Besitzers nicht zuverlässig mit, und ein eigenes Feld würde ein neues CloudKit-Schema verlangen.
enum FriendTitle {
    private static let suffix = " – Regal"

    static func clean(_ name: String) -> String {
        let line = name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return String(line.prefix(60)).trimmingCharacters(in: .whitespaces)
    }
    static func title(for name: String) -> String { clean(name) + suffix }
    /// Name aus dem Titel; nil bei Freigaben aus Version 1.4.0 („Mein Regal“).
    static func name(in share: CKShare) -> String? {
        guard let title = share[CKShare.SystemFieldKey.title] as? String, title.hasSuffix(suffix) else { return nil }
        let name = clean(String(title.dropLast(suffix.count)))
        return name.isEmpty ? nil : name
    }
}

/// Lesbare Kopie eines Artikels für die Freigabe, mit Prüfsumme zum Erkennen von Änderungen.
private struct FriendSnapshot: Sendable {
    let uid: String
    let payload: Data
    let fingerprint: String

    /// Liest im Hintergrund aus einem eigenen Kontext. `total` zählt alle Artikel, auch nicht freigegebene.
    static func make(_ container: ModelContainer, _ scope: FriendScope) throws -> (list: [FriendSnapshot], total: Int) {
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<Item>(predicate: #Predicate<Item> { $0.trashedAt == nil }))
        let shelves = try context.fetch(FetchDescriptor<SmartShelf>()).filter { scope.shelves.contains($0.uid) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var list: [FriendSnapshot] = []
        var seen = Set<String>()
        for item in items where item.isOwned && !item.title.isEmpty {
            guard scope.everything || scope.kinds.contains(item.kindRaw) || shelves.contains(where: { $0.matches(item) }),
                  seen.insert(item.uid).inserted else { continue }
            try autoreleasepool {
                var shared = SharedItem(item)
                let cover = item.coverData
                shared.hasCover = cover != nil
                shared.lent = item.activeLoan != nil
                let payload = try encoder.encode(shared)
                var hash = SHA256()
                hash.update(data: payload)
                if let cover { hash.update(data: cover) }
                list.append(FriendSnapshot(uid: item.uid, payload: payload,
                                           fingerprint: hash.finalize().map { String(format: "%02x", $0) }.joined()))
            }
        }
        return (list, items.count)
    }

    static func covers(_ container: ModelContainer, _ uids: [String]) throws -> [String: Data] {
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<Item>(predicate: #Predicate<Item> { uids.contains($0.uid) }))
        var out: [String: Data] = [:]
        for item in items { out[item.uid] = item.coverData.flatMap { CoverImage.compress($0, maxSide: 400) } }
        return out
    }
}

/// Die eigene Freigabe. Nur das Gerät, auf dem sie eingerichtet wurde, hält die Kopie aktuell: Ein frisch eingerichtetes
/// Gerät mit noch leerer Sammlung könnte sie sonst löschen.
@MainActor @Observable
final class FriendShare {
    static let shared = FriendShare()

    private(set) var share: CKShare?
    private(set) var publishesHere: Bool
    private(set) var scope: FriendScope
    private(set) var busy = false
    private(set) var progress: String?
    private(set) var lastError: String?
    private(set) var lastSync: Date?

    private static let enabledKey = "friendShareHere"
    private static let scopeKey = "friendShareScope"
    private static let syncKey = "friendShareLastSync"
    /// Feld in der Freigabe: Kennung des Geräts, das die Kopie aktuell hält.
    private static let publisherField = "publisher"
    private static let deviceID: String = {
        let key = "friendShareDevice"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()

    private init() {
        let d = UserDefaults.standard
        publishesHere = d.bool(forKey: Self.enabledKey)
        scope = d.data(forKey: Self.scopeKey).flatMap { try? JSONDecoder().decode(FriendScope.self, from: $0) } ?? FriendScope()
        lastSync = d.object(forKey: Self.syncKey) as? Date
    }

    private var database: CKDatabase { FriendCloud.container.privateCloudDatabase }
    private var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: FriendCloud.zoneName, ownerName: CKCurrentUserDefaultName) }
    private var shareID: CKRecord.ID { CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID) }

    /// Eingeladene Personen, die angenommen haben (ohne einen selbst).
    var participantNames: [String] {
        (share?.participants ?? []).filter { $0.role != .owner && $0.acceptanceStatus == .accepted }
            .map { FriendStore.name(of: $0.userIdentity) }
    }

    /// Der Name, den Freunde sehen; leer, solange keiner festgelegt ist.
    var publicName: String { share.flatMap(FriendTitle.name(in:)) ?? "" }

    private func setPublishing(_ on: Bool) {
        publishesHere = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
    }

    private func setScope(_ new: FriendScope) {
        scope = new
        if let d = try? JSONEncoder().encode(new) { UserDefaults.standard.set(d, forKey: Self.scopeKey) }
    }

    /// Fragt iCloud, ob es eine Freigabe gibt.
    func refresh() async {
        guard !busy else { return }
        if let reason = await FriendCloud.unavailableReason() { lastError = reason; return }
        do {
            share = try await fetchShare()
            lastError = nil
            stepBackIfTakenOver()
            // Freigabe wurde beendet: Kopie nicht zurücklassen.
            if share == nil, publishesHere {
                setPublishing(false)
                _ = try? await database.deleteRecordZone(withID: zoneID)
            }
        } catch { lastError = FriendCloud.message(error) }
    }

    /// Ein anderes eigenes Gerät hat die Freigabe übernommen: hier nichts mehr übertragen.
    private func stepBackIfTakenOver() {
        if let share, publishesHere, share[Self.publisherField] as? String != Self.deviceID { setPublishing(false) }
    }

    private func fetchShare() async throws -> CKShare? {
        do { return try await database.record(for: shareID) as? CKShare } catch let e as CKError {
            switch e.code {
            case .unknownItem, .zoneNotFound, .userDeletedZone: return nil
            default: throw e
            }
        }
    }

    /// Richtet die Freigabe ein oder übernimmt sie auf dieses Gerät, danach können Personen eingeladen werden.
    func start(_ newScope: FriendScope, name: String, in container: ModelContainer) async {
        await run {
            _ = try await self.database.save(CKRecordZone(zoneID: self.zoneID))
            try await self.upload(newScope, from: container)
            let target: CKShare
            if let existing = try await self.fetchShare() { target = existing } else {
                target = CKShare(recordZoneID: self.zoneID)
                target[CKShare.SystemFieldKey.title] = String(localized: "Mein Regal") as CKRecordValue
                target.publicPermission = .none
            }
            if !FriendTitle.clean(name).isEmpty {
                target[CKShare.SystemFieldKey.title] = FriendTitle.title(for: name) as CKRecordValue
            }
            target[Self.publisherField] = Self.deviceID as CKRecordValue
            try await self.save(target)
            self.setScope(newScope)
            self.setPublishing(true)
        }
    }

    private func save(_ target: CKShare) async throws {
        let result = try await database.modifyRecords(saving: [target], deleting: [])
        share = try result.saveResults.values.first?.get() as? CKShare
    }

    /// Ändert den Namen, den Freunde sehen.
    func rename(_ name: String) async {
        guard !FriendTitle.clean(name).isEmpty else { return }
        await run {
            guard let target = try await self.fetchShare() else { self.share = nil; return }
            target[CKShare.SystemFieldKey.title] = FriendTitle.title(for: name) as CKRecordValue
            try await self.save(target)
        }
    }

    func change(_ newScope: FriendScope, in container: ModelContainer) async {
        await run {
            try await self.upload(newScope, from: container)
            self.setScope(newScope)
        }
    }

    func update(in container: ModelContainer) async {
        await run {
            self.share = try await self.fetchShare()
            if self.share == nil { self.setPublishing(false) }
            self.stepBackIfTakenOver()
            guard self.publishesHere else { return }
            try await self.upload(self.scope, from: container)
        }
    }

    /// Beim Start und beim Zurückkehren in die App, höchstens alle zehn Minuten.
    func updateIfDue(in container: ModelContainer) async {
        guard publishesHere, !busy, FriendCloud.isEntitled,
              (lastSync ?? .distantPast) < Date.now.addingTimeInterval(-600) else { return }
        await update(in: container)
    }

    /// Beendet die Freigabe und löscht die Kopie aus iCloud. Die eigene Sammlung ist davon nicht betroffen.
    func stop() async {
        await run {
            do { _ = try await self.database.deleteRecordZone(withID: self.zoneID) } catch let e as CKError {
                guard e.code == .zoneNotFound || e.code == .userDeletedZone else { throw e }
            }
            self.share = nil
            self.setPublishing(false)
        }
    }

    private func run(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false; progress = nil }
        if let reason = await FriendCloud.unavailableReason() { lastError = reason; return }
        do { try await work(); lastError = nil } catch { lastError = FriendCloud.message(error) }
    }

    /// Überträgt nur, was sich seit dem letzten Mal geändert hat.
    private func upload(_ scope: FriendScope, from container: ModelContainer) async throws {
        progress = String(localized: "Vergleiche mit iCloud …")
        try? container.mainContext.save()
        let (list, total) = try await Task.detached(priority: .utility) { try FriendSnapshot.make(container, scope) }.value
        let remote = try await remoteFingerprints()
        // Eine leere Sammlung heißt eher „noch nicht aus iCloud geladen“ als „alles gelöscht“.
        guard total > 0 || remote.isEmpty else { return }

        let changed = list.filter { remote[$0.uid] != $0.fingerprint }
        let gone = Set(remote.keys).subtracting(list.map(\.uid)).map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        var sent = 0
        for start in stride(from: 0, to: changed.count, by: 50) {
            let batch = Array(changed[start..<min(start + 50, changed.count)])
            progress = String(localized: "Sende \(sent + batch.count) von \(changed.count) Artikeln …")
            try await send(batch, from: container)
            sent += batch.count
        }
        for start in stride(from: 0, to: gone.count, by: 200) {
            let batch = Array(gone[start..<min(start + 200, gone.count)])
            let result = try await FriendCloud.retrying { try await self.database.modifyRecords(saving: [], deleting: batch) }
            for r in result.deleteResults.values { try r.get() }
        }
        lastSync = .now
        UserDefaults.standard.set(lastSync, forKey: Self.syncKey)
    }

    private func send(_ batch: [FriendSnapshot], from container: ModelContainer) async throws {
        let uids = batch.map(\.uid)
        let covers = try await Task.detached(priority: .utility) { try FriendSnapshot.covers(container, uids) }.value
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Freigabe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var records: [CKRecord] = []
        for (n, snap) in batch.enumerated() {
            let record = CKRecord(recordType: FriendCloud.recordType, recordID: CKRecord.ID(recordName: snap.uid, zoneID: zoneID))
            record["payload"] = snap.payload as NSData
            record["fingerprint"] = snap.fingerprint as NSString
            if let data = covers[snap.uid] {
                let file = folder.appendingPathComponent("\(n).jpg")
                try data.write(to: file)
                record["cover"] = CKAsset(fileURL: file)
            }
            records.append(record)
        }
        let result = try await FriendCloud.retrying {
            try await self.database.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys)
        }
        for r in result.saveResults.values { _ = try r.get() }
    }

    private func remoteFingerprints() async throws -> [String: String] {
        var out: [String: String] = [:]
        var token: CKServerChangeToken?
        var more = true
        while more {
            let since = token
            let page = try await FriendCloud.retrying {
                try await self.database.recordZoneChanges(inZoneWith: self.zoneID, since: since, desiredKeys: ["fingerprint"])
            }
            for (id, result) in page.modificationResultsByID {
                let record = try result.get().record
                if record.recordType == FriendCloud.recordType { out[id.recordName] = record["fingerprint"] as? String ?? "" }
            }
            for d in page.deletions { out[d.recordID.recordName] = nil }
            token = page.changeToken
            more = page.moreComing
        }
        return out
    }
}

/// Eine Sammlung, die jemand anderes für mich freigegeben hat; liegt als Kopie auf dem Gerät.
struct FriendLibrary: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var zoneName: String
    var ownerName: String
    var updatedAt: Date
    var token: Data?
    var items: [SharedItem] = []

    var folder: URL { FriendStore.root.appendingPathComponent(id, isDirectory: true) }
    /// Der Dateiname kommt aus fremden Daten, deshalb gehasht.
    func coverFile(_ uid: String) -> URL {
        folder.appendingPathComponent(FriendStore.hash(uid) + ".jpg")
    }
}

@MainActor @Observable
final class FriendStore {
    static let shared = FriendStore()

    private(set) var friends: [FriendLibrary] = []
    private(set) var busy = false
    private(set) var lastError: String?
    /// Zählt hoch, wenn die Ansicht „Freunde“ geöffnet werden soll (nach dem Annehmen einer Einladung).
    private(set) var openRequest = 0
    private var loaded = false
    private var lastRefresh = Date.distantPast

    nonisolated static let root: URL = {
        var url = URL.applicationSupportDirectory.appendingPathComponent("Freunde", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()

    nonisolated static func hash(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static var unnamed: String { String(localized: "Ohne Namen") }

    /// Name des Besitzers: zuerst der selbst gewählte, dann der von iCloud.
    nonisolated static func ownerName(in share: CKShare) -> String {
        FriendTitle.name(in: share) ?? name(of: share.owner.userIdentity)
    }

    nonisolated static func name(of identity: CKUserIdentity) -> String {
        if let parts = identity.nameComponents {
            let name = PersonNameComponentsFormatter.localizedString(from: parts, style: .default)
            if !name.isEmpty { return name }
        }
        return identity.lookupInfo?.emailAddress ?? identity.lookupInfo?.phoneNumber ?? unnamed
    }

    private var database: CKDatabase { FriendCloud.container.sharedCloudDatabase }

    func loadCache() async {
        guard !loaded else { return }
        loaded = true
        friends = await Task.detached {
            let folders = (try? FileManager.default.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? []
            return folders.compactMap { folder -> FriendLibrary? in
                guard let d = try? Data(contentsOf: folder.appendingPathComponent("library.json")) else { return nil }
                return try? JSONDecoder().decode(FriendLibrary.self, from: d)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }.value
    }

    /// Nur wer schon Freunde hat, fragt beim Zurückkehren in die App nach Neuem.
    func refreshIfDue() async {
        guard FriendCloud.isEntitled else { return }
        await loadCache()
        guard !friends.isEmpty, lastRefresh < Date.now.addingTimeInterval(-600) else { return }
        await refresh()
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await loadCache()
        if let reason = await FriendCloud.unavailableReason() { lastError = reason; return }
        do {
            let zones = try await database.allRecordZones().map(\.zoneID).filter { $0.zoneName == FriendCloud.zoneName }
            var result: [FriendLibrary] = []
            var problem: String?
            for zone in zones {
                let id = Self.hash(zone.ownerName + "/" + zone.zoneName)
                let old = friends.first { $0.id == id }
                do { result.append(try await load(zone, id: id, old: old)) } catch {
                    problem = FriendCloud.message(error)
                    if let old { result.append(old) }
                }
            }
            for gone in friends where !result.contains(where: { $0.id == gone.id }) {
                try? FileManager.default.removeItem(at: gone.folder)
            }
            friends = result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            lastError = problem
            lastRefresh = .now
        } catch { lastError = FriendCloud.message(error) }
    }

    /// Holt die Änderungen einer Freigabe; ohne gültigen Merker wird alles neu geladen.
    private func load(_ zone: CKRecordZone.ID, id: String, old: FriendLibrary?) async throws -> FriendLibrary {
        do { return try await changes(zone, id: id, old: old) } catch let e as CKError where e.code == .changeTokenExpired {
            return try await changes(zone, id: id, old: nil)
        }
    }

    private func changes(_ zone: CKRecordZone.ID, id: String, old: FriendLibrary?) async throws -> FriendLibrary {
        var library = FriendLibrary(id: id, name: old?.name ?? Self.unnamed,
                                    zoneName: zone.zoneName, ownerName: zone.ownerName, updatedAt: .now)
        var items = Dictionary((old?.items ?? []).map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        var token = old?.token.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        if token == nil { items = [:] }
        try FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)

        var more = true
        while more {
            let since = token
            let page = try await FriendCloud.retrying { try await self.database.recordZoneChanges(inZoneWith: zone, since: since) }
            for (recordID, result) in page.modificationResultsByID {
                let record = try result.get().record
                if let share = record as? CKShare {
                    let name = Self.ownerName(in: share)
                    // Einen schon bekannten Namen nicht wieder verlieren.
                    if name != Self.unnamed { library.name = name }
                    continue
                }
                guard record.recordType == FriendCloud.recordType, let payload = record["payload"] as? Data,
                      var item = try? JSONDecoder().decode(SharedItem.self, from: payload), !item.title.isEmpty else { continue }
                item.uid = recordID.recordName
                item.cover = nil
                let file = library.coverFile(item.uid)
                try? FileManager.default.removeItem(at: file)
                if item.hasCover == true, let source = (record["cover"] as? CKAsset)?.fileURL {
                    try? FileManager.default.copyItem(at: source, to: file)
                }
                items[item.uid] = item
            }
            for d in page.deletions {
                items[d.recordID.recordName] = nil
                try? FileManager.default.removeItem(at: library.coverFile(d.recordID.recordName))
            }
            token = page.changeToken
            more = page.moreComing
        }
        // Der Name kann schon mit einer älteren App-Version übertragen worden sein, dann kommt er nicht noch einmal.
        if library.name == Self.unnamed {
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
            if let share = try? await database.record(for: shareID) as? CKShare { library.name = Self.ownerName(in: share) }
        }
        library.items = items.values.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        library.token = token.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        try JSONEncoder().encode(library).write(to: library.folder.appendingPathComponent("library.json"), options: .atomic)
        return library
    }

    /// Einladungslink wurde geöffnet.
    func accept(_ metadata: CKShare.Metadata) async {
        guard FriendCloud.isEntitled else {
            ShareInbox.shared.notice = String(localized: "Teilen über iCloud gibt es nur in der App-Store-Version von Regal.")
            return
        }
        guard metadata.participantRole != .owner else {
            openRequest += 1
            return
        }
        do {
            if metadata.participantStatus != .accepted {
                _ = try await CKContainer(identifier: metadata.containerIdentifier).accept(metadata)
            }
            openRequest += 1
            // Läuft gerade ein Abgleich, kennt er die neue Freigabe noch nicht.
            while busy { try await Task.sleep(for: .milliseconds(300)) }
            await refresh()
        } catch { ShareInbox.shared.notice = String(localized: "Die Einladung konnte nicht angenommen werden: \(FriendCloud.message(error))") }
    }

    /// Verlässt die Freigabe eines Freundes; für alle anderen bleibt sie bestehen.
    func leave(_ friend: FriendLibrary) async {
        let zone = CKRecordZone.ID(zoneName: friend.zoneName, ownerName: friend.ownerName)
        do {
            _ = try await database.deleteRecord(withID: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone))
            try? FileManager.default.removeItem(at: friend.folder)
            friends.removeAll { $0.id == friend.id }
            lastError = nil
        } catch { lastError = FriendCloud.message(error) }
    }
}

/// Fenster des Systems zum Einladen und Verwalten von Personen.
@MainActor
final class ShareInviter: NSObject {
    static let shared = ShareInviter()
    #if canImport(AppKit)
    private var service: NSSharingService?
    #endif

    func show(_ share: CKShare) {
        #if canImport(AppKit)
        guard let service = NSSharingService(named: .cloudSharing) else { return }
        let provider = NSItemProvider()
        provider.registerCloudKitShare(share, container: FriendCloud.container)
        service.delegate = self
        self.service = service
        service.perform(withItems: [provider])
        #else
        let controller = UICloudSharingController(share: share, container: FriendCloud.container)
        controller.availablePermissions = [.allowPrivate, .allowPublic, .allowReadOnly]
        controller.delegate = self
        TopController.present(controller)
        #endif
    }

    private func stopped() { Task { await FriendShare.shared.stop() } }
    private func saved() { Task { await FriendShare.shared.refresh() } }
    private func failed(_ error: Error) { ShareInbox.shared.notice = FriendCloud.message(error) }
}

#if canImport(AppKit)
extension ShareInviter: NSCloudSharingServiceDelegate {
    func sharingService(_ sharingService: NSSharingService, didCompleteForItems items: [Any], error: Error?) {
        if let error, (error as? CocoaError)?.code != .userCancelled { failed(error) }
    }
    func options(for cloudKitSharingService: NSSharingService, share provider: NSItemProvider) -> NSSharingService.CloudKitOptions {
        [.allowPrivate, .allowPublic, .allowReadOnly]
    }
    func sharingService(_ sharingService: NSSharingService, didSave share: CKShare) { saved() }
    func sharingService(_ sharingService: NSSharingService, didStopSharing share: CKShare) { stopped() }
}
#else
extension ShareInviter: UICloudSharingControllerDelegate {
    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) { failed(error) }
    // Den vorhandenen Titel behalten, er enthält den Namen für Freunde.
    func itemTitle(for csc: UICloudSharingController) -> String? {
        csc.share?[CKShare.SystemFieldKey.title] as? String ?? String(localized: "Mein Regal")
    }
    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) { saved() }
    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { stopped() }
}
#endif
