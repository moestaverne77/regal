import Contacts
import SwiftData
import SwiftUI

/// Verleih-Scan: Name einmal wählen, dann Strichcodes scannen – jedes Buch ist verliehen bzw. zurück.
struct LendScanSheet: View {
    enum Mode: String, CaseIterable { case lend = "Verleihen", back = "Zurücknehmen" }
    struct Line: Identifiable { let id = UUID(); let text: String; let ok: Bool }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @StateObject private var scanner = ScannerModel()
    @State private var mode: Mode = .lend
    @State private var name = ""
    @State private var contactID: String?
    @State private var days = 28
    @State private var log: [Line] = []

    private var emptyTitle: String {
        if mode != .lend { return String(localized: "Rückgabe scannen") }
        let who = name.isEmpty ? "…" : name
        return String(localized: "Bücher an \(who) verleihen")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Picker("Modus", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                if mode == .lend {
                    TextField("Name", text: $name).frame(width: 160)
                    ContactPickerButton(title: String(localized: "Kontakt …")) { c in
                        name = CNContactFormatter.string(from: c, style: .fullName) ?? name
                        contactID = c.identifier
                    }
                    .fixedSize()
                    Picker("Rückgabe", selection: $days) {
                        Text("ohne Frist").tag(0)
                        Text("2 Wochen").tag(14)
                        Text("4 Wochen").tag(28)
                        Text("8 Wochen").tag(56)
                    }
                    .frame(width: 170)
                }
                Spacer()
                CameraMenu(scanner: scanner)
            }
            .padding()

            Group {
                switch scanner.status {
                case .denied: ContentUnavailableView("Kein Kamerazugriff", systemImage: "camera.fill")
                case .unavailable: ContentUnavailableView("Keine Kamera gefunden", systemImage: "video.slash")
                default:
                    CameraPreview(session: scanner.session)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal)
                }
            }
            .frame(height: 230)

            if log.isEmpty {
                ContentUnavailableView(emptyTitle,
                                       systemImage: "barcode.viewfinder",
                                       description: Text(mode == .lend ? String(localized: "Gib einen Namen ein und halte die Strichcodes nacheinander vor die Kamera.")
                                                                       : String(localized: "Halte zurückgebrachte Artikel vor die Kamera.")))
                    .frame(maxHeight: .infinity)
            } else {
                List(log) { line in
                    Label(line.text, systemImage: line.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(line.ok ? Color.primary : Color.orange)
                }
                .listStyle(.inset)
            }
            Divider()
            HStack { Spacer(); Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction) }.padding()
        }
        .frame(width: 700, height: 640)
        .task { scanner.continuous = true; await scanner.start() }
        .onChange(of: scanner.lastEvent) { _, e in if let e { handle(e.code) } }
        .onDisappear { scanner.stop() }
    }

    private func add(_ text: String, ok: Bool) { log.insert(Line(text: text, ok: ok), at: 0) }

    private func handle(_ code: String) {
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
            ItemUndo.shared.lent(loan)
            if due != nil { Reminders.requestAuthorization(); Reminders.schedule(for: loan) }
            add("„\(item.title)“ → \(who)", ok: true)
        case .back:
            if let loan = item.activeLoan {
                let who = loan.contactName
                ItemUndo.shared.markReturned(loan)
                add(String(localized: "„\(item.title)“ ist zurück von \(who)"), ok: true)
            } else {
                add(String(localized: "„\(item.title)“ war nicht verliehen."), ok: false)
            }
        }
    }
}
