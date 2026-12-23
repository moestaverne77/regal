import CoreSpotlight
import SwiftData
import SwiftUI

/// Widerrufen (⌘Z) für Änderungen an Artikeln. Bewusst nicht über SwiftData: dort landeten auch Hintergrundläufe
/// (Cover, Preise, iCloud) im Widerrufen-Stapel. Gemerkt wird nur, was eine Aktion tatsächlich geändert hat.
@MainActor
final class ItemUndo {
    static let shared = ItemUndo()
    /// Der Widerrufen-Stapel des Hauptfensters (RootView setzt ihn).
    weak var manager: UndoManager?

    private typealias Step = (undo: () -> Void, redo: () -> Void)
    /// Liest den alten Wert und liefert danach den Schritt, falls sich etwas geändert hat.
    private typealias Watch = (Item) -> () -> Step?

    private static func watch<V: Equatable>(_ key: ReferenceWritableKeyPath<Item, V>) -> Watch {
        { item in
            let old = item[keyPath: key]
            return {
                let new = item[keyPath: key]
                guard new != old else { return nil }
                return (undo: { item[keyPath: key] = old }, redo: { item[keyPath: key] = new })
            }
        }
    }

    private static let watched: [Watch] = [
        watch(\.kindRaw), watch(\.statusRaw), watch(\.startedAt), watch(\.finishedAt),
        watch(\.isWishlist), watch(\.isBorrowed), watch(\.forSale), watch(\.trashedAt),
        watch(\.soldAt), watch(\.soldPrice), watch(\.soldTo), watch(\.manualOrder),
        watch(\.series), watch(\.seriesNumber), watch(\.conditionRaw), watch(\.language),
        watch(\.creator), watch(\.publisher), watch(\.location), watch(\.tagsRaw),
    ]

    /// Führt eine Änderung aus und macht sie widerrufbar. `name` steht im Menü hinter „Widerrufen“.
    func change(_ name: String, _ items: [Item], _ body: () -> Void) {
        let pending = items.flatMap { item in Self.watched.map { $0(item) } }
        body()
        let steps = pending.compactMap { $0() }
        guard !steps.isEmpty else { return }
        register(name, items,
                 undo: { steps.reversed().forEach { $0.undo() } },
                 redo: { steps.forEach { $0.redo() } })
    }

    /// Verleihen: Widerrufen entfernt den Verleih wieder.
    func lent(_ loan: Loan) {
        guard let item = loan.item else { return }
        let name = loan.contactName, contact = loan.contactID, from = loan.lentAt, due = loan.dueAt
        var current: Loan? = loan
        register(String(localized: "Verleihen"), [item], undo: {
            guard let loan = current, let context = loan.modelContext else { return }
            Reminders.cancel(loan)
            item.loanList?.removeAll { $0.uid == loan.uid }
            context.delete(loan)
            current = nil
        }, redo: {
            let again = Loan(item: item, contactName: name, contactID: contact, lentAt: from, dueAt: due)
            item.modelContext?.insert(again)
            Reminders.schedule(for: again)
            current = again
        })
    }

    func markReturned(_ loan: Loan) {
        guard let item = loan.item else { return loan.markReturned() }
        loan.markReturned()
        let at = loan.returnedAt
        register(String(localized: "Rückgabe"), [item],
                 undo: { loan.returnedAt = nil }, redo: { loan.returnedAt = at })
    }

    /// Nach endgültigem Löschen darf nichts mehr auf die gelöschten Artikel zurückgreifen.
    func forget() { manager?.removeAllActions(withTarget: self) }

    private func register(_ name: String, _ items: [Item], undo: @escaping () -> Void, redo: @escaping () -> Void) {
        manager?.registerUndo(withTarget: self) { hub in
            MainActor.assumeIsolated {
                guard items.allSatisfy({ $0.modelContext != nil && !$0.isDeleted }) else { return }
                undo()
                hub.register(name, items, undo: redo, redo: undo)
                Self.refresh(items)
            }
        }
        manager?.setActionName(name)
    }

    /// Erinnerungen und Spotlight an den wiederhergestellten Stand anpassen.
    private static func refresh(_ items: [Item]) {
        for item in items {
            if item.isTrashed {
                Reminders.cancelBorrowed(item)
                item.loans.forEach(Reminders.cancel)
                CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [item.uid])
            } else {
                Reminders.scheduleBorrowed(item)
                item.loans.forEach { Reminders.schedule(for: $0) }
            }
        }
        SpotlightIndexer.index(items.filter { !$0.isTrashed })
    }
}
