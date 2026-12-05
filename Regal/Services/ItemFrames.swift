import SwiftUI

/// Merkt sich, wo jeder Artikel im Regal gerade auf dem Bildschirm liegt – damit ein Buch aus seiner
/// Regalposition herauskommt und wieder dorthin zurückkehrt. Die Rahmen liegen im globalen Fensterkoordinatenraum (Ursprung oben links).
struct ItemFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Bewusst keine @State-Werte: Beim Scrollen ändern sich die Rahmen ständig, das darf nichts neu zeichnen.
final class FrameStore {
    var frames: [String: CGRect] = [:]
    /// Sichtbarer Bereich des Regals (globale Koordinaten).
    var viewport: CGRect = .zero

    /// Liegt der Artikel vollständig im sichtbaren Bereich (mit Rand für Leiste und Schatten)?
    func isVisible(_ uid: String) -> Bool {
        guard let f = frames[uid], viewport != .zero else { return false }
        return viewport.insetBy(dx: 0, dy: 56).contains(f)
    }
}

/// Bitte an das Regal, zu einem Artikel zu scrollen.
struct ScrollRequest: Equatable {
    let uid: String
    let nonce = UUID()
}

extension View {
    func reportFrame(_ uid: String) -> some View {
        background {
            GeometryReader { g in
                Color.clear.preference(key: ItemFramesKey.self, value: [uid: g.frame(in: .global)])
            }
        }
    }
}
