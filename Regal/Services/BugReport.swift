import Foundation
import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Merkt sich die letzten fünf Bedienschritte (nur Orte und Beschriftungen, nie Texteingaben).
@MainActor
final class ClickLog {
    static let shared = ClickLog()
    private(set) var entries: [String] = []
    private var installed = false
    #if canImport(UIKit)
    private var spy: TapSpy?
    private var spied = Set<ObjectIdentifier>()
    #endif

    func record(_ text: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        entries.append("\(f.string(from: Date()))  \(text)")
        if entries.count > 5 { entries.removeFirst(entries.count - 5) }
    }

    #if canImport(AppKit)
    func install() {
        guard !installed else { return }
        installed = true
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { event in
            MainActor.assumeIsolated { ClickLog.shared.handle(event) }
            return event
        }
    }

    private func handle(_ event: NSEvent) {
        if event.type == .keyDown {
            // Nur Tastenkürzel mit ⌘, nie getippte Zeichen.
            if event.modifierFlags.contains(.command), let c = event.charactersIgnoringModifiers, !c.isEmpty {
                let mods = (event.modifierFlags.contains(.shift) ? "⇧" : "") + (event.modifierFlags.contains(.option) ? "⌥" : "") + "⌘"
                record("Tastenkürzel \(mods)\(c.uppercased())")
            } else if event.keyCode == 49 {
                record("Leertaste")
            }
            return
        }
        let title = event.window?.title ?? ""
        let name = title.isEmpty ? "Fenster" : title
        let hit = event.window?.contentView?.hitTest(event.locationInWindow)
        let p = event.locationInWindow
        let verb = event.type == .rightMouseDown ? "Rechtsklick" : "Klick"
        record("\(verb) auf \(Self.describe(hit)) in „\(name)“ (\(Int(p.x)), \(Int(p.y)))")
    }

    private static func describe(_ view: NSView?) -> String {
        var v = view
        for _ in 0..<8 {
            guard let cur = v else { break }
            if let label = cur.accessibilityLabel(), !label.isEmpty { return "„\(label)“" }
            if let title = cur.accessibilityTitle(), !title.isEmpty { return "„\(title)“" }
            if let button = cur as? NSButton, !button.title.isEmpty { return "Knopf „\(button.title)“" }
            if let tip = cur.toolTip, !tip.isEmpty { return "„\(tip)“" }
            v = cur.superview
        }
        // Ohne Beschriftung: nur der Typname, ohne die langen Generics ("NSHostingView<ModifiedContent<…>>" → "NSHostingView").
        return view.map { String(String(describing: type(of: $0)).replacingOccurrences(of: "SwiftUI.", with: "").prefix { $0 != "<" }) } ?? "unbekannt"
    }
    #else
    /// Hängt einen stillen Tippfühler an die Fenster; muss nach dem Start (und bei neuen Fenstern) aufgerufen werden.
    func install() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for w in windows where !spied.contains(ObjectIdentifier(w)) {
            spied.insert(ObjectIdentifier(w))
            let s = spy ?? TapSpy(); spy = s
            let g = UITapGestureRecognizer(target: s, action: #selector(TapSpy.tapped(_:)))
            g.cancelsTouchesInView = false
            g.delaysTouchesEnded = false
            g.delegate = s
            w.addGestureRecognizer(g)
        }
    }

    @MainActor final class TapSpy: NSObject, UIGestureRecognizerDelegate {
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let v = g.view else { return }
            let p = g.location(in: v)
            var hit = v.hitTest(p, with: nil)
            var what = "unbekannt"
            for _ in 0..<8 {
                guard let cur = hit else { break }
                if cur is UITextField || cur is UITextView { what = "Eingabefeld"; break }
                if let l = cur.accessibilityLabel, !l.isEmpty { what = "„\(l)“"; break }
                hit = cur.superview
            }
            ClickLog.shared.record("Tippen auf \(what) (\(Int(p.x)), \(Int(p.y)))")
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
    #endif
}

/// Sammelt die Angaben für einen Fehlerbericht und schickt sie ab.
@MainActor
enum BugReport {
    /// Beim Öffnen des Berichts aufgenommenes Bild des Programmfensters (vor dem Einblenden des Berichts).
    static var screenshot: Data?
    /// Warum kein Bild aufgenommen wurde (wird im Bericht angezeigt, damit man es erkennt).
    static var screenshotNote = ""

    static let repository = "moestaverne77/regal"
    /// Adresse des Relay-Dienstes (siehe tools/bugreport-worker). Leer: es öffnet sich stattdessen das GitHub-Formular.
    static var endpoint: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "RegalBugReportURL") as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
    }
    static var key: String { Bundle.main.object(forInfoDictionaryKey: "RegalBugReportKey") as? String ?? "" }

    // MARK: Fenster aufnehmen

    #if canImport(AppKit)
    /// JPEG über ImageIO (NSBitmapImageRep liefert für Bilder mit Alphakanal oft nichts).
    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Fensterbild über CGWindowListCreateImage (für eigene Fenster ohne Freigabe). Die Funktion ist im neuen SDK als „obsolet“
    /// markiert, existiert aber weiter; deshalb wird sie zur Laufzeit gesucht. Fehlt sie, greift die Ebenenaufnahme.
    private static func windowImage(_ window: NSWindow) -> CGImage? {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let create = unsafeBitCast(symbol, to: Fn.self)
        // optionIncludingWindow = 1 << 3, boundsIgnoreFraming = 1 << 0, nominalResolution = 1 << 9
        return create(.null, 1 << 3, UInt32(window.windowNumber), (1 << 0) | (1 << 9))?.takeRetainedValue()
    }

    /// SwiftUI zeichnet in Ebenen (CALayer); cacheDisplay liefert dabei oft einen veralteten Stand.
    /// Deshalb wird zuerst die Ebene selbst gerendert, ersatzweise cacheDisplay.
    private static func snapshot(_ view: NSView) -> Data? {
        // Beste Quelle: das Fenster, wie es der Fenstermanager zeigt (nicht der Ebenenbaum, der hinterherhinken kann).
        if let window = view.window, let image = windowImage(window), let data = jpeg(image) { return data }
        view.window?.displayIfNeeded()
        let size = view.bounds.size
        let scale: CGFloat = 1                                   // volle Pixel wären unnötig groß
        if let layer = view.layer,
           let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale))
            ctx.scaleBy(x: scale, y: scale)
            if layer.isGeometryFlipped { ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1) }
            layer.render(in: ctx)
            if let image = ctx.makeImage(), let data = jpeg(image) { return data }
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let cg = rep.cgImage else { return nil }
        return jpeg(cg)
    }
    #endif

    static func captureScreenshot() {
        #if canImport(AppKit)
        // Das Fenster, aus dem der Bericht aufgerufen wird (nicht das Berichtsfenster selbst).
        let reportTitle = String(localized: "Fehler melden")
        let candidates = [NSApp.keyWindow, NSApp.mainWindow] + NSApp.orderedWindows.map { Optional($0) }
        screenshot = nil
        var tried: [String] = []
        for case let window? in candidates where window.isVisible && window.title != reportTitle {
            guard let view = window.contentView, view.bounds.width > 50 else { tried.append("\(window.title): kein Inhalt"); continue }
            if let data = snapshot(view) { screenshot = data; break }
            tried.append("\(window.title): Aufnahme fehlgeschlagen")
        }
        screenshotNote = screenshot != nil ? "" : (tried.isEmpty ? "kein passendes Fenster gefunden (\(NSApp.windows.count) Fenster)" : tried.joined(separator: "; "))
        NotificationCenter.default.post(name: .bugReportOpened, object: nil)
        #else
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { screenshot = nil; return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        screenshot = image.jpegData(compressionQuality: 0.7)
        NotificationCenter.default.post(name: .bugReportOpened, object: nil)
        #endif
    }

    // MARK: Angaben

    static func systemInfo() -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #if canImport(AppKit)
        let platform = "macOS"
        let store = Distribution.isAppStore ? "App Store" : "Direktvertrieb"
        #else
        let store = "App Store/TestFlight"
        let platform = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        #endif
        let language = Locale.preferredLanguages.first ?? "?"
        return "Regal \(version) (\(build)) · \(platform) \(os) · \(language) · \(store)"
    }

    /// Einstellungen und ausgeblendete Kategorien; nie Zugangsdaten oder Titel.
    static func settingsText() -> String {
        let defaults = UserDefaults.standard
        let lines = Backup.settingKeys.sorted().compactMap { key -> String? in
            // Persönliches (Adresse, Name, Postleitzahl, Standort, Versicherung) gehört nie in einen Bericht.
            let lower = key.lowercased()
            if ["address", "holder", "postal", "location", "insurance", "household"].contains(where: lower.contains) { return nil }
            guard let v = defaults.object(forKey: key) else { return nil }
            var text = "\(v)"
            if text.count > 200 { text = String(text.prefix(200)) + "…" }
            return "\(key) = \(text)"
        }
        return lines.isEmpty ? "(Standardeinstellungen)" : lines.joined(separator: "\n")
    }

    static func clicksText() -> String {
        ClickLog.shared.entries.isEmpty ? "(keine)" : ClickLog.shared.entries.joined(separator: "\n")
    }

    static func body(description: String, clicks: Bool, settings: Bool) -> String {
        var parts = [description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(keine Beschreibung)" : description,
                     "---", systemInfo()]
        if clicks { parts += ["", "**Letzte Schritte**", "```", clicksText(), "```"] }
        if settings { parts += ["", "**Einstellungen und Ansicht**", "```", settingsText(), "```"] }
        return parts.joined(separator: "\n")
    }

    // MARK: Senden

    enum Result { case sent(String), openedBrowser }

    /// Über den Relay-Dienst als GitHub-Issue; ohne eingerichteten Dienst öffnet sich das GitHub-Formular (Bild in der Zwischenablage).
    static func send(title: String, body: String, screenshot: Data?) async throws -> Result {
        guard let endpoint else {
            var c = URLComponents(string: "https://github.com/\(repository)/issues/new")!
            c.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "labels", value: "bugreport"),
                            URLQueryItem(name: "body", value: String(body.prefix(5500)))]
            #if canImport(AppKit)
            if let s = screenshot, let image = NSImage(data: s) {
                NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([image])
            }
            NSWorkspace.shared.open(c.url!)
            #else
            if let s = screenshot, let image = UIImage(data: s) { UIPasteboard.general.image = image }
            await UIApplication.shared.open(c.url!)
            #endif
            return .openedBrowser
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "X-Regal-Key")
        var json: [String: Any] = ["title": title, "body": body]
        if let screenshot { json["screenshot"] = screenshot.base64EncodedString() }
        request.httpBody = try JSONSerialization.data(withJSONObject: json)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let detail = String(decoding: data.prefix(300), as: UTF8.self)
            throw NSError(domain: "BugReport", code: 1, userInfo: [NSLocalizedDescriptionKey:
                String(localized: "Der Bericht konnte nicht gesendet werden (\((response as? HTTPURLResponse)?.statusCode ?? 0)).") + (detail.isEmpty ? "" : "\n" + detail)])
        }
        let number = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["number"]
        return .sent(number.map { "#\($0)" } ?? "")
    }
}

extension Notification.Name { static let bugReportOpened = Notification.Name("RegalBugReportOpened") }
