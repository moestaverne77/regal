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
