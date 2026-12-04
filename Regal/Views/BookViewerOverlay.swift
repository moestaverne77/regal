import SwiftUI

struct BookViewerRequest: Identifiable {
    let item: Item
    var id: String { item.uid }
}

/// Große 3D-Ansicht: Das Buch wird aus dem Regal gezogen und liegt groß vor dir (mit der Maus drehbar).
/// Gilt für alle Ansichten (Regal, 3D-Regal, Buchrücken, Liste).
struct BookViewerOverlay: View {
    let request: BookViewerRequest
    let infoShown: Bool
    /// Position im aktuellen Regal (für „3 / 34“ und das Durchblättern).
    var position: Int = 0
    var total: Int = 1
    var onStep: (Int) -> Void = { _ in }
    var frames: () -> [String: CGRect] = { [:] }
    var spineFacing = false
    var onToggleInfo: () -> Void
    var onClose: () -> Void

    @State private var closing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let item = request.item
        GeometryReader { geo in
            // Rahmen der Regalplätze liegen im Raum „regalContent“; hier relativ zu dieser Fläche umrechnen.
            let origin = geo.frame(in: .named("regalContent")).origin
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.42)                              // Abdunkelung, damit das Buch im Mittelpunkt steht
                BookSceneView(itemID: item.uid, kind: item.kind, cover: item.coverData, title: item.title,
                              creator: item.creator, container: geo.size,
                              frames: { frames().mapValues { $0.offsetBy(dx: -origin.x, dy: -origin.y) } },
                              spineFacing: spineFacing, closing: closing, animated: !reduceMotion,
                              onClosed: onClose, onBackgroundClick: { closing = true })
                    .accessibilityLabel("\(item.title), große Ansicht")
                caption(item).padding(.bottom, 24)
            }
        }
        .ignoresSafeArea()
        .transition(.opacity)
    }

    @ViewBuilder private func caption(_ item: Item) -> some View {
        let content = HStack(spacing: 14) {
            Button("Vorheriger Artikel", systemImage: "chevron.left") { onStep(-1) }
                .labelStyle(.iconOnly)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(position <= 0)
                .help("Vorheriger Artikel (←)")
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.headline).lineLimit(1)
                if !item.creator.isEmpty { Text(item.creator).font(.caption).foregroundStyle(.secondary) }
            }
            Text("\(position + 1) / \(total)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button("Nächster Artikel", systemImage: "chevron.right") { onStep(1) }
                .labelStyle(.iconOnly)
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(position >= total - 1)
                .help("Nächster Artikel (→)")
            Button(infoShown ? "Informationen ausblenden" : "Informationen", systemImage: "info.circle", action: onToggleInfo)
            Button("Zurückstellen", systemImage: "arrow.uturn.backward") { closing = true }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.regularMaterial, in: .capsule)
        }
    }
}
