import AppKit
import ScreenCaptureKit
import SwiftUI

/// Ein Bild der festen App-Store-Strecke: welche Ansicht, mit welchem Zustand.
struct ScreenshotStep: Equatable {
    let name: String
    let filter: ShelfFilter
    var layout: ShelfLayout? = nil
    var inspector = false
    var viewer = false
    /// Wartezeit, bis die Ansicht fertig geladen ist.
    var wait: Double = 1.6

    static let all: [ScreenshotStep] = [
        .init(name: "01-3D-Regal", filter: .all, layout: .shelf3D),
        .init(name: "02-Regal", filter: .all, layout: .shelf),
        .init(name: "03-Buchruecken", filter: .kind(.book), layout: .spines),
        .init(name: "04-Liste-mit-Details", filter: .all, layout: .table, inspector: true),
        .init(name: "05-3D-Ansicht", filter: .all, layout: .shelf3D, viewer: true, wait: 2.6),
        .init(name: "06-Verkaufssuche", filter: .sell, wait: 2.6),
        .init(name: "07-Bei-eBay-online", filter: .ebayOnline, wait: 6),
        .init(name: "08-Statistik", filter: .stats, wait: 2.6),
    ]
}

/// RootView übernimmt den Schritt (Ansicht wechseln); nil stellt den vorherigen Zustand wieder her.
@MainActor @Observable
final class ScreenshotRouter {
    static let shared = ScreenshotRouter()
    var step: ScreenshotStep?
    var running = false
}

/// Versteckte Menüpunkte (Optionstaste beim Öffnen des Fenster-Menüs): Fenster auf App-Store-Größe bringen
/// und die feste Bilderstrecke aufnehmen.
@MainActor
enum ScreenshotMode {
    /// Zulässige Größen für Mac-App-Store-Bilder (Pixel).
    static let storeSizes: [(Int, Int)] = [(1280, 800), (1440, 900), (2560, 1600), (2880, 1800)]
    private static let marker = "regal-screenshot-mode"
    private static var installed = false
    private static let handler = Handler()

    static func install() {
        guard !installed else { return }
        installed = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ensureMenuItem() }
        }
        nc.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ensureMenuItem() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { ensureMenuItem() }
    }

    /// Echte Alternative („Option“-Variante) zu „Alle nach vorne bringen“: erscheint nur, solange die Optionstaste gehalten wird,
    /// auch wenn das Menü schon offen ist.
    private static func ensureMenuItem() {
        guard let menu = NSApp.windowsMenu else { return }
        if menu.items.contains(where: { $0.representedObject as? String == marker }) { return }
        guard let idx = menu.items.firstIndex(where: { $0.action == #selector(NSApplication.arrangeInFront(_:)) }) else { return }
        let item = NSMenuItem(title: String(localized: "App-Store-Bilder …"), action: #selector(Handler.showPanel), keyEquivalent: "")
        item.target = handler
        item.isAlternate = true
        item.keyEquivalentModifierMask = [.option]
        item.representedObject = marker
        menu.insertItem(item, at: idx + 1)
    }

    private static var window: NSWindow? {
        NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
    }

    final class Handler: NSObject {
        @objc func showPanel() { Task { @MainActor in await ScreenshotMode.panel() } }
    }

    /// Kleine Auswahl: Fenstergröße einstellen oder die Bilderstrecke aufnehmen.
    static func panel() async {
        let a = NSAlert()
        a.messageText = String(localized: "App-Store-Bilder")
        a.informativeText = String(localized: "Stelle zuerst die Fenstergröße ein (die Bilder bekommen genau diese Größe), dann starte die Aufnahme. Regal wechselt dabei selbst durch die Ansichten und legt die Bilder in einen neuen Ordner.")
        a.addButton(withTitle: String(localized: "Bilder erstellen …"))
        a.addButton(withTitle: String(localized: "Fenster 1440 × 900 (→ 2880 × 1800)"))
        a.addButton(withTitle: String(localized: "Fenster 1280 × 800 (→ 2560 × 1600)"))
        a.addButton(withTitle: String(localized: "Abbrechen"))
        switch a.runModal() {
        case .alertFirstButtonReturn: await record()
        case .alertSecondButtonReturn: resize(width: 1440, height: 900)
        case .alertThirdButtonReturn: resize(width: 1280, height: 800)
        default: break
        }
    }

    static func resize(width: CGFloat, height: CGFloat) {
        guard let w = window else { return }
        let area = (w.screen ?? NSScreen.main)?.visibleFrame ?? w.frame
        // Gesamtes Fenster (mit Titelleiste) bekommt genau diese Größe; links oben im sichtbaren Bereich.
        let frame = NSRect(x: area.minX + 20, y: area.maxY - height, width: width, height: height)
        w.setFrame(frame, display: true, animate: true)
        if height > area.height {
            alert(String(localized: "Der Bildschirm ist für diese Fenstergröße zu klein."),
                  String(localized: "Sichtbar sind nur \(Int(area.height)) Punkte Höhe, gebraucht werden \(Int(height)). Nimm die kleinere Größe oder einen größeren Bildschirm."))
        }
    }

    private static func alert(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }

    static func record() async {
        let router = ScreenshotRouter.shared
        guard !router.running, let win = window else { return }
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            alert(String(localized: "Bildschirmaufnahme erlauben"),
                  String(localized: "Erlaube Regal unter Systemeinstellungen › Datenschutz & Sicherheit › Bildschirm- & Systemaudioaufnahme und starte Regal danach neu. Dann noch einmal „App-Store-Bilder erstellen …“ wählen."))
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) }
            return
        }
        let scale = win.backingScaleFactor
        let px = (Int((win.frame.width * scale).rounded()), Int((win.frame.height * scale).rounded()))
        if !storeSizes.contains(where: { $0 == px }) {
            let a = NSAlert()
            a.messageText = String(localized: "Fenstergröße \(px.0) × \(px.1) Pixel passt nicht zum App Store")
            a.informativeText = String(localized: "Erlaubt sind 1280 × 800, 1440 × 900, 2560 × 1600 und 2880 × 1800. Stelle die Größe mit gedrückter Optionstaste im Fenster-Menü ein.")
            a.addButton(withTitle: String(localized: "Abbrechen"))
            a.addButton(withTitle: String(localized: "Trotzdem aufnehmen"))
            if a.runModal() == .alertFirstButtonReturn { return }
        }
        // Zielordner: Schreibtisch vorgeschlagen; die Auswahl gibt der Sandbox den Schreibzugriff.
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.message = String(localized: "Wähle den Ordner, in dem ein neuer Ordner mit den Bildern angelegt wird (z. B. Schreibtisch).")
        panel.prompt = String(localized: "Auswählen")
        guard panel.runModal() == .OK, let base = panel.url else { return }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm"
        let dir = base.appendingPathComponent("Regal App Store Bilder \(f.string(from: .now))", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        router.running = true
        defer { router.step = nil; router.running = false }
        var saved = 0
        var firstError: String?
        for step in ScreenshotStep.all {
            router.step = step
            try? await Task.sleep(for: .seconds(step.wait))
            do {
                let image = try await capture(win, width: px.0, height: px.1)
                try write(image, to: dir.appendingPathComponent("\(step.name).png"))
                saved += 1
            } catch {
                firstError = firstError ?? error.localizedDescription
            }
        }
        router.step = nil
        try? await Task.sleep(for: .seconds(0.6))
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = String(localized: "\(saved) von \(ScreenshotStep.all.count) Bildern gespeichert")
        a.informativeText = firstError.map { String(localized: "Fehler: \($0)") } ?? dir.path
        a.runModal()
        NSWorkspace.shared.activateFileViewerSelecting([dir])
    }

    private static func capture(_ win: NSWindow, width: Int, height: Int) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let target = content.windows.first(where: { $0.windowID == CGWindowID(win.windowNumber) }) else {
            throw NSError(domain: "Regal", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "Fenster nicht gefunden.")])
        }
        let cfg = SCStreamConfiguration()
        cfg.width = width; cfg.height = height
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        cfg.captureResolution = .best
        let raw = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: cfg)
        // Ohne Transparenz (abgerundete Ecken werden schwarz), wie der App Store es verlangt.
        guard let ctx = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return raw }
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
        return ctx.makeImage() ?? raw
    }

    private static func write(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw NSError(domain: "Regal", code: 2, userInfo: [NSLocalizedDescriptionKey: String(localized: "Datei konnte nicht angelegt werden.")])
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Regal", code: 3, userInfo: [NSLocalizedDescriptionKey: String(localized: "Bild konnte nicht gespeichert werden.")])
        }
    }
}
