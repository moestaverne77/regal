import Contacts
import SwiftData
import SwiftUI

struct LoanSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let item: Item

    @State private var name = ""
    @State private var contactID: String?
    @State private var lentAt = Date.now
    @State private var hasDue = false
    @State private var dueAt = Calendar.current.date(byAdding: .day, value: 28, to: .now) ?? .now

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(item.title) {
                    LabeledContent("Verleihen an") {
                        HStack {
                            TextField("Name", text: $name).labelsHidden().multilineTextAlignment(.trailing)
                            ContactPickerButton(title: String(localized: "Kontakt wählen …")) { contact in
                                name = CNContactFormatter.string(from: contact, style: .fullName) ?? name
                                contactID = contact.identifier
                            }
                            .fixedSize()
                        }
                    }
                    DatePicker("Verliehen am", selection: $lentAt, displayedComponents: .date)
                    Toggle("Rückgabe erwartet", isOn: $hasDue)
                    if hasDue {
                        DatePicker("Zurück bis", selection: $dueAt, in: lentAt..., displayedComponents: .date)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Verleihen") {
                    let loan = Loan(item: item, contactName: name.trimmingCharacters(in: .whitespaces),
                                    contactID: contactID, lentAt: lentAt, dueAt: hasDue ? dueAt : nil)
                    context.insert(loan)
                    ItemUndo.shared.lent(loan)
                    if hasDue { Reminders.requestAuthorization(); Reminders.schedule(for: loan) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
        }
        .frame(width: 460, height: 340)
    }
}
