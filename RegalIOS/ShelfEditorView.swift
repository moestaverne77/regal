import SwiftData
import SwiftUI

/// Regeln für ein eigenes, automatisch gefülltes Regal bearbeiten (iPhone/iPad).
struct ShelfEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let shelf: SmartShelf
    let isNew: Bool
    @State private var name: String
    @State private var matchAll: Bool
    @State private var rules: [ShelfRule]

    init(shelf: SmartShelf, isNew: Bool) {
        self.shelf = shelf
        self.isNew = isNew
        _name = State(initialValue: shelf.name)
        _matchAll = State(initialValue: shelf.matchAll)
        _rules = State(initialValue: shelf.rules.isEmpty ? [ShelfRule()] : shelf.rules)
    }

    var body: some View {
        NavigationStack {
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
                        ruleRow($rule)
                    }
                    .onDelete { rules.remove(atOffsets: $0) }
                    Button("Regel hinzufügen", systemImage: "plus.circle") { rules.append(ShelfRule()) }
                }
                if !isNew {
                    Section {
                        Button("Regal löschen", role: .destructive) { context.delete(shelf); dismiss() }
                    }
                }
            }
            .navigationTitle(isNew ? "Neues Regal" : "Regal bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        shelf.name = name.trimmingCharacters(in: .whitespaces)
        shelf.matchAll = matchAll
        shelf.rules = rules
        if isNew { context.insert(shelf) }
        dismiss()
    }

    private func ruleRow(_ rule: Binding<ShelfRule>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Feld", selection: Binding(get: { rule.wrappedValue.field }, set: {
                rule.wrappedValue.field = $0
                rule.wrappedValue.op = $0.ops[0]
                rule.wrappedValue.value = $0.defaultValue
            })) {
                ForEach(RuleField.allCases) { Text($0.label).tag($0) }
            }
            HStack {
                Picker("Bedingung", selection: rule.op) {
                    ForEach(rule.wrappedValue.field.ops) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                valueField(rule)
            }
        }
    }

    @ViewBuilder private func valueField(_ rule: Binding<ShelfRule>) -> some View {
        switch rule.wrappedValue.field {
        case .kind:
            Picker("Wert", selection: rule.value) {
                ForEach(MediaKind.allCases) { Text($0.singular).tag($0.rawValue) }
            }.labelsHidden()
        case .condition:
            Picker("Wert", selection: rule.value) {
                ForEach(Condition.allCases) { Text($0.label).tag($0.rawValue) }
            }.labelsHidden()
        case .lent, .forSale:
            Picker("Wert", selection: rule.value) {
                Text("ja").tag("yes")
                Text("nein").tag("no")
            }.labelsHidden()
        default:
            TextField("Wert", text: rule.value)
                .multilineTextAlignment(.trailing)
        }
    }
}
