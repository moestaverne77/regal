import SwiftUI

/// Cover aus dem Netz in groß (Suchergebnisse vor dem Hinzufügen).
struct RemoteCoverPreview: View {
    let url: URL?
    var maxWidth: CGFloat = 340
    var maxHeight: CGFloat = 520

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
        .frame(maxWidth: maxWidth, maxHeight: maxHeight)
        .frame(minWidth: 160, minHeight: 160)
    }
}
