import AppKit
import Observation
import SwiftUI

/// Hilfsfunktionen für die eigene Reihenfolge.
enum ManualOrder {
    /// Liste, wie sie nach dem Ablegen der `uids` auf `target` aussähe (nil, wenn sich nichts ändert).
    static func moved(_ list: [Item], uids: Set<String>, onto target: String) -> [Item]? {
        let moving = list.filter { uids.contains($0.uid) }
        guard let first = moving.first, !uids.contains(target),
              let from = list.firstIndex(where: { $0.uid == first.uid }),
              let to = list.firstIndex(where: { $0.uid == target }) else { return nil }
        var order = list.filter { !uids.contains($0.uid) }
        guard let ti = order.firstIndex(where: { $0.uid == target }) else { return nil }
        order.insert(contentsOf: moving, at: from < to ? ti + 1 : ti)
        return order
    }
}

/// Verfolgt das Ziehen im Regal: Während der gezogene Artikel über einem anderen schwebt,
/// zeigt das Regal schon die neue Reihenfolge, die übrigen Artikel machen also Platz.
@MainActor @Observable
final class ReorderCoordinator {
    var enabled = false
    private(set) var dragging: Set<String> = []
    /// Reihenfolge (uids), die gerade als Vorschau gezeigt wird; nil = keine Vorschau.
    private(set) var order: [String]?
    /// Aktuelle Basisliste in gespeicherter Reihenfolge (setzt RootView).
    var base: () -> [Item] = { [] }
    /// Speichert die endgültige Reihenfolge.
    var commit: ([String]) -> Void = { _ in }
    private var watcher: Task<Void, Never>?

    /// Basisliste mit der Vorschau-Reihenfolge.
    func displayed(_ current: [Item]? = nil) -> [Item] {
        let list = current ?? base()
        guard let order else { return list }
        let byID = Dictionary(list.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        let arranged = order.compactMap { byID[$0] }
        return arranged.count == list.count ? arranged : list
    }

    func begin(_ uids: [String]) {
        guard enabled else { return }
        dragging = Set(uids); order = nil
        watcher?.cancel()
        // Es gibt kein „Ziehen abgebrochen“-Signal: Maustaste losgelassen und nichts abgelegt → Vorschau zurücknehmen.
        watcher = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .milliseconds(120)) }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.reset() }
        }
    }

    /// Der gezogene Artikel schwebt über `item`: Vorschau neu berechnen (relativ zur aktuellen Anzeige).
    func hover(_ item: Item, targeted: Bool) {
        guard enabled, targeted, !dragging.isEmpty, !dragging.contains(item.uid),
              let moved = ManualOrder.moved(displayed(), uids: dragging, onto: item.uid) else { return }
        let new = moved.map(\.uid)
        if new != order { order = new }
    }

    /// Ablegen: die gezeigte Vorschau wird zur gespeicherten Reihenfolge.
    func drop(onto item: Item, payloads: [String]) -> Bool {
        guard enabled else { return false }
        var final = order
        if final == nil {
            let uids = dragging.isEmpty ? Set(ItemDrag.uids(from: payloads)) : dragging
            final = ManualOrder.moved(base(), uids: uids, onto: item.uid)?.map(\.uid)
        }
        reset()
        guard let final else { return false }
        commit(final)
        return true
    }

    func reset() { watcher?.cancel(); dragging = []; order = nil }
}
