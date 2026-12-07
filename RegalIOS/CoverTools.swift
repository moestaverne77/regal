import SwiftUI
import UIKit

/// Kamera für ein Cover-Foto.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// Cover aus mehreren Quellen suchen und eines auswählen.
struct CoverSearchSheet: View {
    let item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [CoverCandidate] = []
    @State private var loading = true

    var body: some View {
        NavigationStack {
            ScrollView {
                if loading {
                    ProgressView("Suche Cover …").padding(.top, 40)
                } else if candidates.isEmpty {
                    Text("Keine Cover gefunden.").foregroundStyle(.secondary).padding(.top, 40)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], spacing: 14) {
                    ForEach(candidates) { c in
                        Button {
                            item.coverData = CoverImage.optimized(c.data)
                            dismiss()
                        } label: {
                            VStack(spacing: 4) {
                                if let image = PlatformImage(data: c.data) {
                                    Image(platform: image).resizable().scaledToFit().frame(height: 140)
                                }
                                Text(c.source).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle("Cover suchen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .task {
                let query = [item.title, item.creator].filter { !$0.isEmpty }.joined(separator: " ")
                candidates = await CoverFinder().candidates(barcode: item.barcode, query: query, kind: item.kind)
                loading = false
            }
        }
    }
}
