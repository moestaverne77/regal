import Foundation
import UserNotifications

/// Lokale Mitteilung am Rückgabetag um 9 Uhr.
enum Reminders {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func schedule(for loan: Loan) {
        guard loan.returnedAt == nil, let due = loan.dueAt, let item = loan.item else { return }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: due)
        comps.hour = 9
        guard let fire = Calendar.current.date(from: comps), fire > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rückgabe fällig"
        content.body = "„\(item.title)“ sollte heute von \(loan.contactName) zurückkommen."
        content.sound = .default
        let request = UNNotificationRequest(identifier: loan.uid, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        UNUserNotificationCenter.current().add(request)
    }

    static func cancel(_ loan: Loan) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [loan.uid])
    }

    static func resync(_ items: [Item]) {
        for loan in items.flatMap(\.loans) where loan.returnedAt == nil { schedule(for: loan) }
    }
}
