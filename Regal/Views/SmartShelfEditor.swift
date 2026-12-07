import SwiftData
import SwiftUI

/// Regeln für ein eigenes, automatisch gefülltes Regal bearbeiten.
struct SmartShelfEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let shelf: SmartShelf
    let isNew: Bool
    @State private var name: String
    @State private var matchAll: Bool
    @State private var rules: [ShelfRule]
    @State private var saveError: String?

    init(shelf: SmartShelf, isNew: Bool) {
        self.shelf = shelf; self.isNew = isNew
        _name = State(initialValue: shelf.name)
        _matchAll = State(initialValue: shelf.matchAll)
        _rules = State(initialValue: shelf.rules.isEmpty ? [ShelfRule()] : shelf.rules)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text("z. B. Krimis über 4 Sterne"))
                    Picker("Artikel passen, wenn", selection: $matchAll) {
                        Text("alle Regeln zutreffen").tag(true)
                        Text("mindestens eine Regel zutrifft").tag(false)
                    }
                }
                Section("Regeln") {
                    ForEach($rules) { $rule in
                        HStack {
                            Picker("", selection: Binding(get: { rule.field }, set: {
                                rule.field = $0; rule.op = $0.ops[0]; rule.value = $0.defaultValue
                            })) {
                                ForEach(RuleField.allCases) { Text($0.label).tag($0) }
                            }
                            .labelsHidden().frame(width: 170)
                            Picker("", selection: $rule.op) {
                                ForEach(rule.field.ops) { Text($0.label).tag($0) }
                            }
                            .labelsHidden().frame(width: 110)
                            valueField($rule)
                            Button("Regel entfernen", systemImage: "minus.circle") { rules.removeAll { $0.id == rule.id } }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    Button("Regel hinzufügen", systemImage: "plus.circle") { rules.append(ShelfRule()) }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if !isNew {
                    Button("Regal löschen", role: .destructive) { context.delete(shelf); dismiss() }
                }
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sichern") {
                    let target = isNew ? SmartShelf(name: "") : shelf
                    if isNew { context.insert(target) }
                    target.name = name.trimmingCharacters(in: .whitespaces)
                    target.matchAll = matchAll
                    target.rules = rules
                    do { try context.save() } catch { saveError = error.localizedDescription; return }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
        }
        .frame(width: 640, height: 460)
        .alert("Regal konnte nicht gesichert werden", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(saveError ?? "") }
    }

    @ViewBuilder private func valueField(_ rule: Binding<ShelfRule>) -> some View {
        switch rule.wrappedValue.field {
        case .kind:
            Picker("", selection: rule.value) {
                ForEach(MediaKind.allCases) { Text($0.singular).tag($0.rawValue) }
            }.labelsHidden()
        case .condition:
            Picker("", selection: rule.value) {
                ForEach(Condition.allCases) { Text($0.label).tag($0.rawValue) }
            }.labelsHidden()
        case .lent, .forSale:
            Picker("", selection: rule.value) {
                Text("ja").tag("yes"); Text("nein").tag("no")
            }.labelsHidden()
        default:
            TextField("Wert", text: rule.value).labelsHidden()
        }
    }
}
