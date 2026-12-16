import AppKit
import SwiftUI

/// Großes, flaches Bild des Covers (z. B. einer Sammelkarte) in voller Seitentreue.
struct CoverPreviewImage: View {
    let item: Item
    var maxWidth: CGFloat = 340
    var maxHeight: CGFloat = 520

    var body: some View {
        if let data = item.coverData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(maxWidth: maxWidth, maxHeight: maxHeight)
        }
    }
}

/// Zeigt nach kurzem Verweilen mit der Maus das Cover groß in einem Vorschaufenster.
/// Lässt sich unter Einstellungen ausschalten.
struct HoverCoverPreview: ViewModifier {
    let item: Item
    @State private var show = false
    @State private var wait: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                wait?.cancel()
                // Einstellung erst beim Überfahren lesen (kein @AppStorage in jeder Zelle).
                let enabled = UserDefaults.standard.object(forKey: "hoverPreview") as? Bool ?? true
                guard inside, enabled, item.coverData != nil else { show = false; return }
                wait = Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { show = true }
                }
            }
            .popover(isPresented: $show, arrowEdge: .trailing) {
                CoverPreviewImage(item: item).padding(10)
                    .interactiveDismissDisabled(false)
            }
    }
}

extension View {
    func hoverCoverPreview(_ item: Item) -> some View { modifier(HoverCoverPreview(item: item)) }
}

/// Leertaste oder zweiter Klick auf eine Sammelkarte: das Bild groß und flach, wie die Übersicht von macOS.
struct CardPreviewOverlay: View {
    let item: Item
    var onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).onTapGesture(perform: onClose)
            VStack(spacing: 12) {
                CoverPreviewImage(item: item, maxWidth: 620, maxHeight: 780)
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
                Text(item.title).font(.headline).foregroundStyle(.white)
                if !item.creator.isEmpty { Text(item.creator).font(.callout).foregroundStyle(.white.opacity(0.7)) }
            }
            .padding(40)
            Button("Schließen", action: onClose).keyboardShortcut(.cancelAction).opacity(0).frame(width: 0, height: 0)
        }
        .transition(.opacity)
        .accessibilityLabel("\(item.title), große Ansicht")
    }
}
