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
    private(set) var target: String?
    var commit: ([String], String) -> Void = { _, _ in }
    private var clearTask: Task<Void, Never>?

    func begin(_ uids: [String]) {
        guard enabled else { return }
        clearTask?.cancel()
        dragging = Set(uids); target = nil
    }

    func hover(_ item: Item, targeted: Bool) {
        guard enabled, !dragging.isEmpty else { return }
        clearTask?.cancel()
        if targeted {
            if !dragging.contains(item.uid), target != item.uid { target = item.uid }
        } else {
            // Kurz warten: beim Wechsel zwischen zwei Artikeln kommt „raus“ vor „rein“.
            clearTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { self?.reset() }
            }
        }
    }

    /// Ablegen auf einem Artikel (auch auf der Lücke des gezogenen Artikels selbst).
    func drop(onto item: Item, payloads: [String]) -> Bool {
        guard enabled else { return false }
        let uids = dragging.isEmpty ? ItemDrag.uids(from: payloads) : Array(dragging)
        let t = dragging.contains(item.uid) ? target : item.uid
        reset()
        guard let t, !uids.isEmpty else { return false }
        commit(uids, t)
        return true
    }

    func reset() { clearTask?.cancel(); dragging = []; target = nil }
}
