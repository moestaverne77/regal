import AppKit
import Observation
import SwiftUI
import WebKit

/// Gemeinsamer Auslöser für die Vorschau: Menüs und Listen rufen `open` auf, RootView zeigt das Fenster.
@MainActor @Observable
final class WebPreview {
    static let shared = WebPreview()
    struct Request: Identifiable {
        let id = UUID(); let url: URL; let title: String
        /// Sieht jede besuchte Adresse; gibt true zurück, wenn die Vorschau sich schließen soll (z. B. nach einer Anmeldung).
        var interceptor: ((URL) -> Bool)?
    }
    var request: Request?
    func open(_ url: URL, title: String) { request = Request(url: url, title: title) }
}

/// Kleiner eingebauter Browser: Seite ansehen, ohne die App zu verlassen.
/// „Im Browser öffnen“ übergibt die Adresse an den Standardbrowser und holt ihn nach vorn.
struct WebPreviewSheet: View {
    let request: WebPreview.Request
    @Environment(\.dismiss) private var dismiss
    @State private var nav = WebNav()
    @State private var importInfo: PageInfo?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("Zurück", systemImage: "chevron.left") { nav.view?.goBack() }
                    .disabled(!nav.canGoBack)
                Button("Vor", systemImage: "chevron.right") { nav.view?.goForward() }
                    .disabled(!nav.canGoForward)
                Button(nav.isLoading ? "Stopp" : "Neu laden", systemImage: nav.isLoading ? "xmark" : "arrow.clockwise") {
                    if nav.isLoading { nav.view?.stopLoading() } else { nav.view?.reload() }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(nav.title.isEmpty ? request.title : nav.title).font(.headline).lineLimit(1)
                    Text(nav.url?.host ?? request.url.host ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Zur Wunschliste", systemImage: "heart") { grabPage() }
                    .help("Artikeldaten, Bild und Preis dieser Seite übernehmen")
                Button("Im Browser öffnen", systemImage: "safari") { openExternally() }
                    .buttonStyle(.borderedProminent)
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .labelStyle(.iconOnly)
            .padding(10)
            if nav.isLoading { ProgressView(value: nav.progress).progressViewStyle(.linear) } else { Divider() }
            WebViewRepresentable(url: request.url, nav: nav)
        }
        .sheet(item: $importInfo) { ImportLinkSheet(prefill: $0) }
        .onChange(of: nav.url) { _, u in
            if let u, request.interceptor?(u) == true { dismiss() }
        }
        .frame(minWidth: 860, idealWidth: 960, minHeight: 600, idealHeight: 700)
    }

    /// Liest die gerade angezeigte Seite (so, wie du sie siehst) und öffnet die Übernahme.
    private func grabPage() {
        guard let view = nav.view else { return }
        let pageURL = nav.url ?? request.url
        view.evaluateJavaScript("document.documentElement.outerHTML") { result, _ in
            let html = (result as? String) ?? ""
            Task { @MainActor in importInfo = PageImport.parse(html: html, url: pageURL) }
        }
    }

    private func openExternally() {
        let url = nav.url ?? request.url
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true                     // Browser in den Vordergrund holen
        NSWorkspace.shared.open(url, configuration: config) { _, _ in }
        dismiss()
    }
}

@MainActor @Observable
final class WebNav {
    var canGoBack = false
    var canGoForward = false
    var isLoading = true
    var progress = 0.0
    var title = ""
    var url: URL?
    weak var view: WKWebView?
}

private struct WebViewRepresentable: NSViewRepresentable {
    let url: URL
    let nav: WebNav

    func makeCoordinator() -> Coordinator { Coordinator(nav) }

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = context.coordinator
        nav.view = view
        context.coordinator.observe(view)
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let nav: WebNav
        private var tokens: [NSKeyValueObservation] = []
        init(_ nav: WebNav) { self.nav = nav }

        func observe(_ v: WKWebView) {
            tokens = [
                v.observe(\.canGoBack, options: [.initial, .new]) { [nav] v, _ in Task { @MainActor in nav.canGoBack = v.canGoBack } },
                v.observe(\.canGoForward, options: [.initial, .new]) { [nav] v, _ in Task { @MainActor in nav.canGoForward = v.canGoForward } },
                v.observe(\.isLoading, options: [.initial, .new]) { [nav] v, _ in Task { @MainActor in nav.isLoading = v.isLoading } },
                v.observe(\.estimatedProgress, options: [.initial, .new]) { [nav] v, _ in Task { @MainActor in nav.progress = v.estimatedProgress } },
                v.observe(\.title, options: [.initial, .new]) { [nav] v, _ in Task { @MainActor in nav.title = v.title ?? "" } },
                v.observe(\.url, options: [.initial, .new]) { [nav] v, _ in Task { @MainActor in nav.url = v.url } },
            ]
        }

        // Links mit target=_blank in derselben Ansicht öffnen.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.targetFrame == nil, let url = action.request.url { webView.load(URLRequest(url: url)); decisionHandler(.cancel); return }
            decisionHandler(.allow)
        }
    }
}
