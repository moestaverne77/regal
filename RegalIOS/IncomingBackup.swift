import SwiftData
import SwiftUI

/// Öffnet ein Regal-Backup (.json), das per AirDrop, Dateien-App oder "Öffnen mit …" an Regal übergeben wird.
/// So kommt ein am Mac erstelltes (verschlüsseltes) Backup ohne iCloud auf das iPhone oder iPad.
struct IncomingBackupModifier: ViewModifier {
    @Environment(\.modelContext) private var context
    @Query private var items: [Item]
    @State private var data: Data?
    @State private var askPassword = false
    @State private var password = ""
    @State private var confirm = false
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                if ShareInbox.accepts(url) { ShareInbox.shared.open(url); return }
                guard url.isFileURL, url.pathExtension.lowercased() == "json" else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do { data = try Data(contentsOf: url); confirm = true }
                catch { message = error.localizedDescription }
            }
            .confirmationDialog("Backup wiederherstellen?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Wiederherstellen") { start() }
                Button("Abbrechen", role: .cancel) { data = nil }
            } message: {
                Text("Fehlende Artikel werden ergänzt, vorhandene bleiben unverändert. Einstellungen und Zugänge aus dem Backup überschreiben die hier gespeicherten.")
            }
            .alert("Backup-Kennwort", isPresented: $askPassword) {
                SecureField("Kennwort", text: $password)
                Button("Öffnen") { openWithPassword() }
                Button("Abbrechen", role: .cancel) { data = nil; password = "" }
            } message: { Text("Dieses Backup ist verschlüsselt. Gib das Kennwort ein, mit dem es gesichert wurde.") }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
    }

    private func start() {
        guard let d = data else { return }
        if BackupCrypto.isEncrypted(d) {
            if let pw = Backup.storedPassword, let plain = try? BackupCrypto.decrypt(d, password: pw) { finish(plain) }
            else { password = ""; askPassword = true }
        } else { finish(d) }
    }

    private func openWithPassword() {
        guard let d = data else { return }
        do { finish(try BackupCrypto.decrypt(d, password: password)) }
        catch { message = error.localizedDescription }
        password = ""
    }

    private func finish(_ plain: Data) {
        data = nil
        do { message = try Backup.restoreJSON(plain, existing: items, into: context) }
        catch { message = String(localized: "Import fehlgeschlagen: \(error.localizedDescription)") }
    }
}

extension View {
    func acceptsBackupFiles() -> some View { modifier(IncomingBackupModifier()) }
}
