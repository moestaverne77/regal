import SwiftData
import SwiftUI

struct LoansView: View {
    @State private var showScan = false
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]

    private var lent: [Loan] {
        items.compactMap(\.activeLoan).sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
    }
    private var borrowed: [Item] { items.filter(\.isBorrowed).sorted { $0.title < $1.title } }

    var body: some View {
        List {
                Section("Verliehen") {
                    if lent.isEmpty { Text("Gerade ist nichts verliehen.").foregroundStyle(.secondary) }
                    ForEach(lent, id: \.uid) { loan in
                        if let item = loan.item {
                            NavigationLink(value: item) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                    Text(detail(loan)).font(.caption)
                                        .foregroundStyle(loan.isOverdue ? Color.red : Color.secondary)
                                }
                            }
                            .swipeActions { Button("Zurück") { loan.markReturned() }.tint(.green) }
                        }
                    }
                }
                if !borrowed.isEmpty {
                    Section("Ausgeliehen") {
                        ForEach(borrowed) { item in
                            NavigationLink(value: item) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                    Text(item.borrowedFrom).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        .navigationTitle("Verliehen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Verleih-Scan", systemImage: "barcode.viewfinder") { showScan = true }
            }
        }
        .fullScreenCover(isPresented: $showScan) { LendScanView() }
    }

    private func detail(_ loan: Loan) -> String {
        let to = String(localized: "an \(loan.contactName)")
        guard let due = loan.dueAt else { return to }
        return "\(to) · " + String(localized: "fällig \(due.formatted(date: .abbreviated, time: .omitted))")
    }
}
