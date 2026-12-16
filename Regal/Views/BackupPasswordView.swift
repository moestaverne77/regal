import SwiftUI

/// Kennwort für Backups. Mit Kennwort enthält jedes Backup zusätzlich alle Zugänge (verschlüsselt).
struct BackupPasswordSection: View {
    @State private var hasPassword = Backup.storedPassword != nil
    @State private var password = ""
    @State private var repeated = ""
    @State private var showing = false
    @State private var confirmRemove = false

    private var valid: Bool { password.count >= 8 && password == repeated }

    var body: some View {
        Section {
            if hasPassword {
                Label("Backups werden verschlüsselt und enthalten alle Zugänge.", systemImage: "lock.fill")
                Button("Kennwort anzeigen …") { showing = true }
                Button("Kennwort entfernen …", role: .destructive) { confirmRemove = true }
            } else {
                SecureField("Neues Kennwort (mindestens 8 Zeichen)", text: $password)
                SecureField("Kennwort wiederholen", text: $repeated)
                Button("Kennwort festlegen") {
                    Keychain.set(password, for: Backup.passwordKey)
                    password = ""; repeated = ""; hasPassword = true
                }
                .disabled(!valid)
                if !password.isEmpty, !repeated.isEmpty, password != repeated {
                    Text("Die beiden Kennwörter sind nicht gleich.").font(.caption).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Backup-Kennwort")
        } footer: {
            Text("Mit Kennwort enthält jedes Backup zusätzlich alle Zugänge (API-Schlüssel, eBay-Anmeldung, momox) und ist mit AES-256 verschlüsselt. Ohne Kennwort enthält es nur die Sammlung. Merke dir das Kennwort gut: Ohne es lässt sich ein verschlüsseltes Backup nicht mehr öffnen. Regal speichert es im Schlüsselbund dieses Geräts.")
        }
        .alert("Backup-Kennwort", isPresented: $showing) {
            Button("OK", role: .cancel) {}
        } message: { Text(Backup.storedPassword ?? "") }
        .alert("Kennwort entfernen?", isPresented: $confirmRemove) {
            Button("Entfernen", role: .destructive) { Keychain.set("", for: Backup.passwordKey); hasPassword = false }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Neue Backups sind dann nicht mehr verschlüsselt und enthalten keine Zugänge. Schon erstellte verschlüsselte Backups brauchen weiter das alte Kennwort.") }
    }
}
