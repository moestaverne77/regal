import AppKit
import Contacts
import ContactsUI
import SwiftUI

/// Öffnet den systemeigenen Kontakte-Picker (läuft außerhalb der App, braucht keine Kontakte-Freigabe).
struct ContactPickerButton: NSViewRepresentable {
    var title: String
    var onPick: (CNContact) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeNSView(context: Context) -> NSButton {
        let b = NSButton(title: title, target: context.coordinator, action: #selector(Coordinator.show(_:)))
        b.bezelStyle = .rounded
        return b
    }
    func updateNSView(_ nsView: NSButton, context: Context) {
        nsView.title = title
        context.coordinator.onPick = onPick
    }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var onPick: (CNContact) -> Void
        private let picker = CNContactPicker()
        init(onPick: @escaping (CNContact) -> Void) { self.onPick = onPick }

        @objc func show(_ sender: NSButton) {
            picker.delegate = self
            picker.showRelativeToRect(sender.bounds, ofView: sender, preferredEdge: .maxY)
        }
        func contactPicker(_ picker: CNContactPicker, didSelect contact: CNContact) { onPick(contact) }
    }
}
