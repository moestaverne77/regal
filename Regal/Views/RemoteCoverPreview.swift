import SwiftUI

/// Cover aus dem Netz in groß (Suchergebnisse vor dem Hinzufügen).
struct RemoteCoverPreview: View {
    let url: URL?
    /// Breite zu Höhe des Covers (Karten 0,72, Bücher 0,66 …); bestimmt die feste Größe der Vorschau.
    var aspect: CGFloat = 0.72
    var height: CGFloat = 640

    private var secure: URL? {
        guard let url else { return nil }
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if c?.scheme == "http" { c?.scheme = "https" }
        return c?.url ?? url
    }

    var body: some View {
        AsyncImage(url: secure) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            case .failure:
                Label("Kein Bild verfügbar", systemImage: "photo").foregroundStyle(.secondary)
            default:
                ProgressView().controlSize(.large)
            }
        }
        .frame(width: height * min(max(aspect, 0.5), 1.3), height: height)
    }
}
