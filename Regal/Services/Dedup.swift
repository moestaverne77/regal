import Foundation
import SwiftData

/// Führt Doppelte zusammen, die nach einer iCloud-Synchronisierung entstehen können
/// (z. B. wenn dieselbe Sicherung auf zwei Geräten wiederhergestellt wurde).
/// Gleiche `uid` = derselbe Artikel. Der vollständigste Eintrag bleibt, Verleihe und Wertverläufe wandern dorthin.
enum Dedup {
    /// Liefert die Zahl der entfernten Duplikate.
    @MainActor @discardableResult
    static func run(_ context: ModelContext) -> Int {
        var removed = 0
        removed += mergeItems(context)
        removed += mergeShelves(context)
        if removed > 0 { try? context.save() }
        return removed
    }

    /// Wie vollständig ein Eintrag ist (mehr ausgefüllte Felder = höher).
    private static func score(_ i: Item) -> Int {
        var s = 0
        if i.coverData != nil { s += 3 }
        if !i.creator.isEmpty { s += 1 }
        if !i.genre.isEmpty { s += 1 }
        if !i.publisher.isEmpty { s += 1 }
        if !i.barcode.isEmpty { s += 1 }
        if !i.summary.isEmpty { s += 1 }
        if !i.notes.isEmpty { s += 1 }
        if i.valueMedian != nil { s += 1 }
        if i.rating > 0 { s += 1 }
        s += i.loans.count + i.snapshots.count
        return s
    }

    @MainActor
    private static func mergeItems(_ context: ModelContext) -> Int {
        guard let all = try? context.fetch(FetchDescriptor<Item>()) else { return 0 }
        var removed = 0
        for (_, group) in Dictionary(grouping: all, by: \.uid) where group.count > 1 {
            let sorted = group.sorted { score($0) != score($1) ? score($0) > score($1) : $0.addedAt < $1.addedAt }
            let keeper = sorted[0]
            for dup in sorted.dropFirst() {
                for loan in dup.loans {
                    if keeper.loans.contains(where: { $0.uid == loan.uid }) { context.delete(loan) } else { loan.item = keeper }
                }
                for snap in dup.snapshots {
                    if keeper.snapshots.contains(where: { $0.date == snap.date }) { context.delete(snap) } else { snap.item = keeper }
                }
                context.delete(dup)
                removed += 1
            }
        }
        return removed
    }

    @MainActor
    private static func mergeShelves(_ context: ModelContext) -> Int {
        guard let all = try? context.fetch(FetchDescriptor<SmartShelf>()) else { return 0 }
        var removed = 0
        for (_, group) in Dictionary(grouping: all, by: \.uid) where group.count > 1 {
            for dup in group.sorted(by: { $0.createdAt < $1.createdAt }).dropFirst() {
                context.delete(dup)
                removed += 1
            }
        }
        return removed
    }
}
