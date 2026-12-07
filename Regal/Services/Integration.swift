import AppIntents
import CoreSpotlight
import SwiftData
import UniformTypeIdentifiers

/// Ein gemeinsamer Container für App und Siri/Kurzbefehle.
/// iCloud-Sync ist opt-in (Einstellungen) und braucht die iCloud-Capability, siehe README.
@MainActor
enum Store {
    static let container: ModelContainer = {
        let schema = Schema([Item.self, Loan.self, ValueSnapshot.self, SmartShelf.self])
        let sync = UserDefaults.standard.bool(forKey: "iCloudSync")
        var failure: String?
        do {
            let c = try ModelContainer(for: schema, configurations: ModelConfiguration(cloudKitDatabase: sync ? .automatic : .none))
            SyncMonitor.reportStore(cloudRequested: sync, failure: nil)
            return c
        } catch {
            failure = error.localizedDescription
        }
        // Fallback: lokal, falls iCloud nicht verfügbar ist.
        SyncMonitor.reportStore(cloudRequested: sync, failure: failure)
        return try! ModelContainer(for: schema, configurations: ModelConfiguration(cloudKitDatabase: .none))
    }()
}

enum SpotlightIndexer {
    static func index(_ items: [Item]) {
        let searchable = items.filter { $0.isOwned }.map { item -> CSSearchableItem in
            let a = CSSearchableItemAttributeSet(contentType: .content)
            a.title = item.title
            a.contentDescription = [item.creator, item.kind.singular, item.activeLoan.map { String(localized: "verliehen an \($0.contactName)") }]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            a.keywords = [item.creator, item.genre, item.barcode] + item.tags
            if let d = item.coverData, d.count < 300_000 { a.thumbnailData = d }
            return CSSearchableItem(uniqueIdentifier: item.uid, domainIdentifier: "regal.items", attributeSet: a)
        }
        CSSearchableIndex.default().indexSearchableItems(searchable)
    }
}

struct LentItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Verliehene Artikel anzeigen"
    static let description = IntentDescription("Nennt alle Artikel, die gerade verliehen sind.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let loans = ((try? Store.container.mainContext.fetch(FetchDescriptor<Loan>())) ?? []).filter { $0.returnedAt == nil }
        guard !loans.isEmpty else { return .result(dialog: "Aktuell ist nichts verliehen.") }
        let text = loans.map { String(localized: "„\($0.item?.title ?? "?")“ an \($0.contactName)") }.joined(separator: ", ")
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Verliehen: \(text).")))
    }
}

struct WhoHasItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Wer hat meinen Artikel?"
    @Parameter(title: "Titel", requestValueDialog: "Welchen Artikel meinst du?") var query: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let items = (try? Store.container.mainContext.fetch(FetchDescriptor<Item>())) ?? []
        guard let item = items.first(where: { $0.title.localizedCaseInsensitiveContains(query) }) else {
            return .result(dialog: "Ich finde „\(query)“ nicht in deinem Regal.")
        }
        if let loan = item.activeLoan {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "„\(item.title)“ hat \(loan.contactName) seit dem \(loan.lentAt.formatted(date: .long, time: .omitted)).")))
        }
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "„\(item.title)“ ist bei dir\(item.location.isEmpty ? "" : " (\(item.location))").")))
    }
}

struct RegalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LentItemsIntent(),
                    phrases: ["Was habe ich in \(.applicationName) verliehen"],
                    shortTitle: "Verliehen", systemImageName: "person.crop.circle.badge.clock")
        AppShortcut(intent: WhoHasItemIntent(),
                    phrases: ["Wer hat meinen Artikel in \(.applicationName)"],
                    shortTitle: "Wer hat …?", systemImageName: "questionmark.circle")
    }
}
