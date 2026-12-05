import SwiftUI

/// Darstellungsgröße der Regale (Cover, 3D-Körper, Buchrücken). Gespeichert als Faktor um 1,0.
enum ShelfZoom {
    static let key = "shelfZoom"
    static let range: ClosedRange<Double> = 0.55...1.9
    static func clamp(_ v: Double) -> Double { min(range.upperBound, max(range.lowerBound, v)) }
}

/// Zwei-Finger-Zoom (Trackpad) auf dem Regal.
struct PinchZoom: ViewModifier {
    @AppStorage(ShelfZoom.key) private var zoom = 1.0
    @State private var base: Double?

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            MagnifyGesture()
                .onChanged { v in
                    if base == nil { base = zoom }
                    zoom = ShelfZoom.clamp((base ?? zoom) * v.magnification)
                }
                .onEnded { _ in base = nil })
    }
}

extension View {
    func pinchZoom() -> some View { modifier(PinchZoom()) }
}
