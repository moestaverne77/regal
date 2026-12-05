import AppKit
import SwiftUI

/// Sorgt dafür, dass ein Fenster nie größer als der sichtbare Bereich des Bildschirms ist,
/// vollständig auf dem Bildschirm liegt und vom Nutzer in der Größe geändert werden kann.
struct ScreenFit: NSViewRepresentable {
    var minSize = NSSize(width: 460, height: 320)

    func makeNSView(context: Context) -> NSView {
        let view = FitView()
        view.minSize = minSize
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class FitView: NSView {
        var minSize = NSSize(width: 460, height: 320)
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                self.fit(window)
            }
            // Auch nach dem Wechsel auf einen anderen oder kleineren Bildschirm erneut prüfen.
            for name in [NSWindow.didChangeScreenNotification, NSApplication.didChangeScreenParametersNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self, weak window] _ in
                    guard let self, let window else { return }
                    self.fit(window)
                })
            }
        }

        private func fit(_ window: NSWindow) {
            guard let screen = window.screen ?? NSScreen.main else { return }
            let area = screen.visibleFrame
            window.styleMask.insert(.resizable)
            window.contentMinSize = minSize
            window.maxSize = area.size

            var frame = window.frame
            frame.size.width = min(frame.width, area.width)
            frame.size.height = min(frame.height, area.height)
            frame.origin.x = max(area.minX, min(frame.origin.x, area.maxX - frame.width))
            frame.origin.y = max(area.minY, min(frame.origin.y, area.maxY - frame.height))
            if frame != window.frame { window.setFrame(frame, display: true, animate: false) }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
