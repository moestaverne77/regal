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
        /// Artikel, für den gesucht wird: Dann kann ein Preis der Seite per Klick übernommen werden.
        var item: Item?
    }
    var request: Request?
    func open(_ url: URL, title: String, item: Item? = nil) { request = Request(url: url, title: title, item: item) }
}

/// Kleiner eingebauter Browser: Seite ansehen, ohne die App zu verlassen.
/// „Im Browser öffnen“ übergibt die Adresse an den Standardbrowser und holt ihn nach vorn.
struct WebPreviewSheet: View {
    let request: WebPreview.Request
    @Environment(\.dismiss) private var dismiss
    @State private var nav = WebNav()
    @State private var importInfo: PageInfo?
    @State private var pricePick: PricePick?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("Zurück", systemImage: "chevron.left") { nav.view?.goBack() }
                    .disabled(!nav.canGoBack)
                Button("Vor", systemImage: "chevron.right") { nav.view?.goForward() }
                    .disabled(!nav.canGoForward)
                Button(nav.isLoading ? String(localized: "Stopp") : String(localized: "Neu laden"), systemImage: nav.isLoading ? "xmark" : "arrow.clockwise") {
                    if nav.isLoading { nav.view?.stopLoading() } else { nav.view?.reload() }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(nav.title.isEmpty ? request.title : nav.title).font(.headline).lineLimit(1)
                    Text(nav.url?.host ?? request.url.host ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if request.item != nil {
                    Button("Preis übernehmen", systemImage: "eurosign.circle") { grabPrice() }
                        .help("Den Preis dieser Seite für deinen Artikel übernehmen")
                }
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
        .sheet(item: $pricePick) { pick in
            if let item = request.item { TakePriceSheet(item: item, pick: pick) }
        }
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

    /// Liest den Preis der angezeigten Seite; ist keiner erkennbar, kann er von Hand eingetragen werden.
    private func grabPrice() {
        guard let view = nav.view else { return }
        let pageURL = nav.url ?? request.url
        view.evaluateJavaScript("document.documentElement.outerHTML") { result, _ in
            let html = (result as? String) ?? ""
            let info = PageImport.parse(html: html, url: pageURL)
            Task { @MainActor in pricePick = PricePick(price: info.price, host: pageURL.host ?? "", url: pageURL) }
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

struct PricePick: Identifiable {
    let id = UUID()
    var price: Double?
    var host: String
    var url: URL
}

/// Bestätigt einen auf einer Seite gefundenen Preis und legt fest, wofür er gilt.
struct TakePriceSheet: View {
    @Bindable var item: Item
    let pick: PricePick
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var target = Target.value

    enum Target: String, CaseIterable, Identifiable {
        case value = "Marktwert", paid = "Einkaufspreis", ask = "Mein Verkaufspreis"
        var id: String { rawValue }
    }

    private var price: Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Preis übernehmen").font(.headline)
            Text(item.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            if pick.price == nil {
                Label("Auf der Seite war kein Preis zu erkennen. Trag ihn von Hand ein.", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
            }
            TextField("Preis in €", text: $text)
            Picker("Gilt als", selection: $target) {
                ForEach(Target.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(note).font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Übernehmen") { apply(); dismiss() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled((price ?? 0) <= 0)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { text = pick.price.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? "" }
    }

    private var note: String {
        switch target {
        case .value: String(localized: "Ersetzt den geschätzten Wert (Quelle: \(pick.host)). Die Statistik und der Verlauf nutzen ihn.")
        case .paid: String(localized: "Trägt den Preis als Einkaufspreis ein.")
        case .ask: String(localized: "Merkt den Preis als Verkaufspreis vor und markiert den Artikel „Zu verkaufen“.")
        }
    }

    private func apply() {
        guard let p = price else { return }
        switch target {
        case .value:
            item.valueLow = p; item.valueMedian = p; item.valueHigh = p
            item.valueCount = 1; item.valueSource = pick.host; item.valueUpdatedAt = .now
            let day = Calendar.current.startOfDay(for: .now)
            if let today = item.snapshots.first(where: { $0.date == day }) { today.median = p }
            else { item.modelContext?.insert(ValueSnapshot(item: item, date: day, median: p)) }
        case .paid:
            item.purchasePrice = p
        case .ask:
            item.valueMedian = p
            item.valueSource = String(localized: "Eigener Preis"); item.valueUpdatedAt = .now
            item.forSale = true
        }
    }
}
