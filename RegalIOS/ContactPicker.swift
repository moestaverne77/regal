import ContactsUI
import SwiftUI

/// System-Dialog zur Auswahl eines Kontakts (ohne Zugriff auf das ganze Adressbuch).
struct ContactPicker: UIViewControllerRepresentable {
    var onPick: (String, String) -> Void   // Name, Kontakt-ID

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let vc = CNContactPickerViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: (String, String) -> Void
        init(onPick: @escaping (String, String) -> Void) { self.onPick = onPick }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.givenName
            onPick(name, contact.identifier)
        }
    }
}
