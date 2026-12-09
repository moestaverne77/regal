import AppKit
import SwiftUI

struct BookViewerRequest: Identifiable {
    let item: Item
    var id: String { item.uid }
}

/// Große 3D-Ansicht: Das Buch wird aus dem Regal gezogen und liegt groß vor dir (mit der Maus drehbar).
/// Gilt für alle Ansichten (Regal, 3D-Regal, Buchrücken, Liste).
struct BookViewerOverlay: View {
    let request: BookViewerRequest
    let infoShown: Bool
    /// Position im aktuellen Regal (für „3 / 34“ und das Durchblättern).
    var position: Int = 0
    var total: Int = 1
    var onStep: (Int) -> Void = { _ in }
    var frames: () -> [String: CGRect] = { [:] }
    var spineFacing = false
    var onToggleInfo: () -> Void
    var onClose: () -> Void

    @State private var closing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let item = request.item
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.42)                                  // Abdunkelung, damit das Buch im Mittelpunkt steht
            BookSceneView(itemID: item.uid, kind: item.kind, cover: item.coverData, title: item.title,
                          creator: item.creator, pages: item.pageCount, tracks: item.tracklist, summary: item.summary, frames: frames,
                          spineFacing: spineFacing, closing: closing, animated: !reduceMotion,
                          onClosed: onClose, onBackgroundClick: { closing = true })
                .accessibilityLabel("\(item.title), große Ansicht")
            caption(item).padding(.bottom, 24)
        }
        .transition(.opacity)
        .task(id: item.uid) {
            // Buch ohne Beschreibung: einmal still in den Katalogen suchen; sie erscheint dann auf der Rückseite.
            if item.kind == .book, item.summary.isEmpty, !item.barcode.isEmpty, TrackList.markTried("summary-" + item.uid) {
                if let d = await LookupService().draft(code: item.barcode, kind: .book, provider: .automatic), !d.summary.isEmpty,
                   item.summary.isEmpty {
                    item.summary = d.summary
                }
            }
            // LP oder CD ohne Titelliste: einmal still suchen, die Liste erscheint dann auf der Rückseite.
            guard item.kind == .lp || item.kind == .cd, item.tracklist.isEmpty, TrackList.markTried(item.uid) else { return }
            if let t = await TrackList.fetch(discogsID: item.discogsID, barcode: item.barcode, title: item.title, creator: item.creator) {
                item.tracklist = t
            }
        }
        .arrowKeysStep(canStep: { $0 < 0 ? position > 0 : position < total - 1 }, onStep: onStep, onSpace: { closing = true })
    }

    @ViewBuilder private func caption(_ item: Item) -> some View {
        let content = HStack(spacing: 14) {
            Button("Vorheriger Artikel", systemImage: "chevron.left") { onStep(-1) }
                .labelStyle(.iconOnly)
                .disabled(position <= 0)
                .help("Vorheriger Artikel (←)")
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.headline).lineLimit(1)
                if !item.creator.isEmpty { Text(item.creator).font(.caption).foregroundStyle(.secondary) }
            }
            Text("\(position + 1) / \(total)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button("Nächster Artikel", systemImage: "chevron.right") { onStep(1) }
                .labelStyle(.iconOnly)
                .disabled(position >= total - 1)
                .help("Nächster Artikel (→)")
            Button(infoShown ? String(localized: "Informationen ausblenden") : String(localized: "Informationen"), systemImage: "info.circle", action: onToggleInfo)
            Button("Zurückstellen", systemImage: "arrow.uturn.backward") { closing = true }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.regularMaterial, in: .capsule)
        }
    }
}

/// Pfeiltasten blättern durch die Artikel, aber nur solange kein Eingabefeld den Fokus hat.
/// In einem Textfeld (z. B. im Informationsbereich) bewegen die Pfeile weiter den Cursor.
private struct ArrowKeyStepper: ViewModifier {
    let canStep: (Int) -> Bool
    let onStep: (Int) -> Void
    let onSpace: () -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                          event.keyCode == 123 || event.keyCode == 124 || event.keyCode == 49 else { return event }
                    // Eingabefeld aktiv? Dann ist der Feld-Editor (NSText) der First Responder.
                    if NSApp.keyWindow?.firstResponder is NSText { return event }
                    if event.keyCode == 49 { onSpace(); return nil }       // Leertaste stellt das Buch zurück
                    let direction = event.keyCode == 123 ? -1 : 1
                    if canStep(direction) { onStep(direction) }
                    return nil
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}

private extension View {
    func arrowKeysStep(canStep: @escaping (Int) -> Bool, onStep: @escaping (Int) -> Void, onSpace: @escaping () -> Void) -> some View {
        modifier(ArrowKeyStepper(canStep: canStep, onStep: onStep, onSpace: onSpace))
    }
}
