import AppKit
import SwiftData
import SwiftUI

/// Auswahlrahmen wie im Finder: mit gedrückter Maustaste auf freier Fläche ziehen, alle berührten Artikel werden markiert.
/// Mit ⌘ oder ⇧ kommen sie zur bisherigen Auswahl dazu. Beginnt das Ziehen auf einem Artikel, wird er wie bisher verschoben.
private struct RubberBandSelection: ViewModifier {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var onEnd: () -> Void

    /// Rahmen der sichtbaren Artikel. Bewusst keine @State-Werte: Beim Scrollen ändern sie sich ständig.
    @State private var store = FrameStore()
    @State private var band: CGRect?
    /// Auswahl, die beim Ziehen erhalten bleibt (mit ⌘/⇧); nil = gerade wird kein Rahmen gezogen.
    @State private var base: Set<PersistentIdentifier>?

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(ItemFramesKey.self) { store.frames = $0 }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { store.viewport = $0 }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged(changed)
                .onEnded { _ in
                    if base != nil { onEnd() }
                    band = nil; base = nil
                })
            .overlay(alignment: .topLeading) {
                if let band {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.15))
                        .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1))
                        .frame(width: band.width, height: band.height)
                        .offset(x: band.minX - store.viewport.minX, y: band.minY - store.viewport.minY)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
    }

    private func changed(_ value: DragGesture.Value) {
        let start = value.startLocation
        if base == nil {
            // Nicht auf einem Artikel (dort wird gezogen) und nicht auf dem Rollbalken.
            guard !store.frames.values.contains(where: { $0.contains(start) }),
                  start.x < store.viewport.maxX - 16 else { return }
            let flags = NSEvent.modifierFlags
            base = flags.contains(.command) || flags.contains(.shift) ? selection : []
        }
        let rect = CGRect(x: min(start.x, value.location.x), y: min(start.y, value.location.y),
                          width: abs(value.location.x - start.x), height: abs(value.location.y - start.y))
        band = rect
        let hit = items.filter { item in store.frames[item.uid].map(rect.intersects) ?? false }.map(\.id)
        selection = (base ?? []).union(hit)
    }
}

extension View {
    func rubberBandSelection(_ items: [Item], selection: Binding<Set<PersistentIdentifier>>, onEnd: @escaping () -> Void = {}) -> some View {
        modifier(RubberBandSelection(items: items, selection: selection, onEnd: onEnd))
    }
}
