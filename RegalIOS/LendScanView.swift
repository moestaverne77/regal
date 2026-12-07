import SwiftData
import SwiftUI

/// Verleih-Scan: Name einmal wählen, dann Strichcodes scannen – jedes Buch ist verliehen bzw. zurück.
struct LendScanView: View {
    enum Mode: String, CaseIterable { case lend = "Verleihen", back = "Zurücknehmen" }
    struct Line: Identifiable { let id = UUID(); let text: String; let ok: Bool }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @State private var mode: Mode = .lend
    @State private var name = ""
    @State private var contactID: String?
    @State private var days = 28
    @State private var log: [Line] = []
    @State private var pickContact = false
    @State private var lastCode = ""
    @State private var lastTime = Date.distantPast

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Picker("Modus", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if mode == .lend {
                        HStack {
                            TextField("Name", text: $name)
                            Button("Kontakt …", systemImage: "person.crop.circle") { pickContact = true }
                                .labelStyle(.iconOnly)
                        }
                        Picker("Rückgabe", selection: $days) {
                            Text("ohne Frist").tag(0)
                            Text("2 Wochen").tag(14)
                            Text("4 Wochen").tag(28)
                            Text("8 Wochen").tag(56)
                        }
                    }
                }
                .scrollDisabled(true)
                .frame(height: mode == .lend ? 190 : 80)

                if BarcodeScannerView.isAvailable {
                    BarcodeScannerView(continuous: true) { handle($0) }
                        .frame(height: 220)
                } else {
                    ContentUnavailableView("Kein Scanner verfügbar", systemImage: "camera.fill")
                        .frame(height: 220)
                }

                if log.isEmpty {
                    ContentUnavailableView(mode == .lend ? String(localized: "Gib einen Namen ein und halte die Strichcodes nacheinander vor die Kamera.")
                                                         : String(localized: "Halte zurückgebrachte Artikel vor die Kamera."),
                                           systemImage: "barcode.viewfinder")
                        .frame(maxHeight: .infinity)
                } else {
                    List(log) { line in
                        Label(line.text, systemImage: line.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(line.ok ? Color.primary : Color.orange)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Verleih-Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .sheet(isPresented: $pickContact) {
                ContactPicker { n, id in name = n; contactID = id; pickContact = false }
            }
        }
    }

    private func add(_ text: String, ok: Bool) { log.insert(Line(text: text, ok: ok), at: 0) }

    private func handle(_ code: String) {
        // Derselbe Code kommt bei laufender Kamera mehrfach: kurz ignorieren.
        if code == lastCode, Date.now.timeIntervalSince(lastTime) < 3 { return }
        lastCode = code; lastTime = .now
        guard let item = items.first(where: { ($0.barcode == code || $0.uid == code) && $0.isOwned }) else {
            add(String(localized: "Nicht im Regal: \(code)"), ok: false); return
        }
        switch mode {
        case .lend:
            let who = name.trimmingCharacters(in: .whitespaces)
            guard !who.isEmpty else { add(String(localized: "Bitte zuerst einen Namen eingeben."), ok: false); return }
            if let loan = item.activeLoan { add(String(localized: "„\(item.title)“ ist schon an \(loan.contactName) verliehen."), ok: false); return }
            let due = days > 0 ? Calendar.current.date(byAdding: .day, value: days, to: .now) : nil
            let loan = Loan(item: item, contactName: who, contactID: contactID, lentAt: .now, dueAt: due)
            context.insert(loan)
            if due != nil { Reminders.requestAuthorization(); Reminders.schedule(for: loan) }
            add("„\(item.title)“ → \(who)", ok: true)
        case .back:
            if let loan = item.activeLoan {
                let who = loan.contactName
                loan.markReturned()
                add(String(localized: "„\(item.title)“ ist zurück von \(who)"), ok: true)
            } else {
                add(String(localized: "„\(item.title)“ war nicht verliehen."), ok: false)
            }
        }
    }
}
