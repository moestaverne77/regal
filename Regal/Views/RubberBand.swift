import AppKit
import SwiftData
import SwiftUI

/// Auswahlrahmen wie im Finder: mit gedrückter Maustaste auf freier Fläche ziehen, alle berührten Artikel werden markiert.
/// Mit ⌘ oder ⇧ kommen sie zur bisherigen Auswahl dazu. Beginnt das Ziehen auf einem Artikel, wird er wie bisher verschoben.
private struct RubberBandSelection: ViewModifier {
    let items: [Item]
    @Binding var selection: Set<PersistentIdentifier>
    var flight: DragFlight
    var onEnd: () -> Void

    /// Rahmen der sichtbaren Artikel. Bewusst keine @State-Werte: Beim Scrollen ändern sie sich ständig.
    @State private var store = FrameStore()
    @State private var band: CGRect?
    /// Auswahl, die beim Ziehen erhalten bleibt (mit ⌘/⇧); nil = gerade wird kein Rahmen gezogen.
    @State private var base: Set<PersistentIdentifier>?

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(ItemFramesKey.self) { store.frames = $0 }
            .onAppear { flight.frames = { [store] in store.frames } }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { store.viewport = $0 }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged(changed)
                .onEnded { _ in
                    if base != nil { onEnd() }
                    band = nil; base = nil
                })
            .overlay(alignment: .topLeading) {
                if let band {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.15))
                        .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1))
                        .frame(width: band.width, height: band.height)
                        .offset(x: band.minX - store.viewport.minX, y: band.minY - store.viewport.minY)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) { FlightOverlay(flight: flight, store: store) }
    }

    private func changed(_ value: DragGesture.Value) {
        let start = value.startLocation
        if base == nil {
            // Nicht auf einem Artikel (dort wird gezogen) und nicht auf dem Rollbalken.
            guard !store.frames.values.contains(where: { $0.contains(start) }),
                  start.x < store.viewport.maxX - 16 else { return }
            let flags = NSEvent.modifierFlags
            base = flags.contains(.command) || flags.contains(.shift) ? selection : []
        }
        let rect = CGRect(x: min(start.x, value.location.x), y: min(start.y, value.location.y),
                          width: abs(value.location.x - start.x), height: abs(value.location.y - start.y))
        band = rect
        let hit = items.filter { item in store.frames[item.uid].map(rect.intersects) ?? false }.map(\.id)
        selection = (base ?? []).union(hit)
    }
}

extension View {
    func rubberBandSelection(_ items: [Item], selection: Binding<Set<PersistentIdentifier>>, flight: DragFlight,
                             onEnd: @escaping () -> Void = {}) -> some View {
        modifier(RubberBandSelection(items: items, selection: selection, flight: flight, onEnd: onEnd))
    }
}

/// Bild unter dem Mauszeiger beim Ziehen: Die angefassten Artikel liegen als Stapel übereinander,
/// obenauf der gegriffene, dazu die Stückzahl.
struct DragStack: View {
    let item: Item
    let selected: [Item]

    private var group: [Item] {
        selected.contains { $0.uid == item.uid } ? [item] + selected.filter { $0.uid != item.uid } : [item]
    }

    var body: some View {
        let group = group
        // Mehr als fünf Cover sieht man im Stapel nicht; die Zahl nennt alle.
        let shown = Array(group.prefix(5).enumerated()).reversed()
        ZStack {
            ForEach(Array(shown), id: \.element.uid) { i, entry in
                CoverView(item: entry)
                    .frame(width: 70, height: 96)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .rotationEffect(.degrees(i == 0 ? 0 : (i % 2 == 0 ? -1 : 1) * Double(i) * 3))
                    .offset(x: CGFloat(i) * 5, y: CGFloat(i) * -4)
            }
        }
        .padding(24)                                  // Platz für versetzte Cover und die Zahl
        .overlay(alignment: .topTrailing) {
            if group.count > 1 {
                Text(group.count, format: .number)
                    .font(.system(size: 14, weight: .bold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Color.red, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white, lineWidth: 1.5))
                    .padding(2)
            }
        }
    }
}

/// Flug der angefassten Artikel: von ihren Plätzen zum Mauszeiger und nach dem Loslassen wieder zurück.
/// Die Cover werden dafür über dem Regal gezeichnet; unter dem Zeiger selbst liegt das Ziehbild (`DragStack`).
@MainActor @Observable
final class DragFlight {
    struct Ghost: Identifiable {
        let item: Item
        /// Lage und Größe in Fensterkoordinaten.
        var rect: CGRect
        var id: String { item.uid }
    }

    /// Artikel, die gerade unterwegs sind (ihr Platz im Regal wird abgedunkelt).
    private(set) var uids: Set<String> = []
    private(set) var ghosts: [Ghost] = []

    /// Aktuelle Rahmen der sichtbaren Artikel (setzt die Regalansicht).
    @ObservationIgnored var frames: () -> [String: CGRect] = { [:] }
    @ObservationIgnored private var task: Task<Void, Never>?

    private static let stack = CGSize(width: 70, height: 96)
    private static let duration = 0.24

    func begin(_ items: [Item]) {
        task?.cancel()
        ghosts = []
        uids = Set(items.map(\.uid))
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            task = Task { [weak self] in
                await Self.waitForRelease()
                if !Task.isCancelled { self?.uids = [] }
            }
            return
        }
        let start = frames()
        // Höchstens 30 fliegende Cover, mehr sieht man ohnehin nicht.
        let flying = items.compactMap { item in start[item.uid].map { Ghost(item: item, rect: $0) } }.prefix(30)
        task = Task { [weak self] in
            // Hinflug: Ziel ist der Zeiger, auch wenn er sich währenddessen bewegt.
            await self?.animate { t in
                guard let pointer = Self.pointer() else { return [] }
                return flying.map { Ghost(item: $0.item, rect: Self.blend($0.rect, Self.around(pointer), t)) }
            }
            if Task.isCancelled { return }
            self?.ghosts = []                                   // jetzt zeigt das Ziehbild den Stapel
            var last = Self.pointer()
            while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 {
                last = Self.pointer() ?? last
                try? await Task.sleep(for: .milliseconds(30))
            }
            // Kurz warten, bis das Ablegen (neue Reihenfolge, andere Kategorie) verarbeitet ist.
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, let from = last, let home = self?.frames() else { return }
            // Rückflug zu den jetzigen Plätzen; was nicht mehr zu sehen ist, fliegt nicht.
            let back = flying.compactMap { g in home[g.item.uid].map { Ghost(item: g.item, rect: $0) } }
            await self?.animate { t in back.map { Ghost(item: $0.item, rect: Self.blend(Self.around(from), $0.rect, t)) } }
            if Task.isCancelled { return }
            self?.ghosts = []
            self?.uids = []
        }
    }

    private func animate(_ frame: (Double) -> [Ghost]) async {
        let began = Date()
        while !Task.isCancelled {
            let p = min(1, Date().timeIntervalSince(began) / Self.duration)
            ghosts = frame(p * p * (3 - 2 * p))                 // sanft anfahren und abbremsen
            if p >= 1 { return }
            try? await Task.sleep(for: .milliseconds(12))
        }
    }

    private static func waitForRelease() async {
        while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .milliseconds(60)) }
    }

    /// Mauszeiger in den Fensterkoordinaten von SwiftUI (Ursprung oben links).
    private static func pointer() -> CGPoint? {
        guard let window = NSApp.mainWindow ?? NSApp.keyWindow, let view = window.contentView else { return nil }
        let p = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        return CGPoint(x: p.x, y: view.isFlipped ? p.y : view.bounds.height - p.y)
    }

    private static func around(_ p: CGPoint) -> CGRect {
        CGRect(x: p.x - stack.width / 2, y: p.y - stack.height / 2, width: stack.width, height: stack.height)
    }

    private static func blend(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
        CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t,
               width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
    }
}

private struct FlightOverlay: View {
    let flight: DragFlight
    let store: FrameStore

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(flight.ghosts) { ghost in
                CoverView(item: ghost.item)
                    .frame(width: ghost.rect.width, height: ghost.rect.height, alignment: .top)
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                    .offset(x: ghost.rect.minX - store.viewport.minX, y: ghost.rect.minY - store.viewport.minY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
