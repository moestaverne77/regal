import SwiftUI

/// Schneidet das Cover nachträglich zu (Ränder entfernen, Ausschnitt anpassen).
struct CoverCropSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: Item

    private enum Lock: String, CaseIterable, Identifiable {
        case free, cover, square
        var id: String { rawValue }
    }

    @State private var image: PlatformImage?
    @State private var pixels = CGSize(width: 1, height: 1)
    /// Ausschnitt in Bruchteilen des Bildes, Ursprung oben links.
    @State private var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var lock: Lock = .free
    @State private var start: CGRect?
    @State private var failed = false

    private let minSize: CGFloat = 0.05

    private func label(_ l: Lock) -> String {
        switch l {
        case .free: String(localized: "Frei")
        case .cover: String(localized: "Format des Typs")
        case .square: String(localized: "Quadrat")
        }
    }

    /// Breite / Höhe in Pixeln, oder nil bei freiem Zuschnitt.
    private var ratio: CGFloat? {
        switch lock {
        case .free: nil
        case .cover: item.kind.coverAspect
        case .square: 1
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Cover zuschneiden").font(.headline)
            if let image {
                GeometryReader { geo in
                    let ir = fit(in: geo.size)
                    ZStack(alignment: .topLeading) {
                        Image(platform: image).resizable()
                            .frame(width: ir.width, height: ir.height)
                            .position(x: ir.midX, y: ir.midY)
                        let f = frame(in: ir)
                        Path { p in p.addRect(ir); p.addRect(f) }
                            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                            .allowsHitTesting(false)
                        Rectangle().strokeBorder(Color.white, lineWidth: 1.5)
                            .frame(width: f.width, height: f.height)
                            .position(x: f.midX, y: f.midY)
                            .contentShape(Rectangle())
                            .gesture(moveGesture(ir))
                        ForEach(0..<4, id: \.self) { i in
                            let pt = corner(i, in: f)
                            Circle().fill(Color.white).overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                                .frame(width: 18, height: 18)
                                .contentShape(Circle().inset(by: -10))
                                .position(pt)
                                .gesture(cornerGesture(i, ir))
                        }
                    }
                    .coordinateSpace(name: "crop")
                }
                .frame(minHeight: 280)
            } else if failed {
                ContentUnavailableView("Kein Bild", systemImage: "photo")
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }

            Picker("Seitenverhältnis", selection: $lock) {
                ForEach(Lock.allCases) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: lock) { _, _ in applyLock() }

            Text("Ziehe die Ecken oder verschiebe den Ausschnitt.").font(.caption).foregroundStyle(.secondary)

            HStack {
                Button("Zurücksetzen") { rect = CGRect(x: 0, y: 0, width: 1, height: 1); applyLock() }
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Zuschneiden") { apply() }.keyboardShortcut(.defaultAction).disabled(image == nil)
            }
        }
        .padding()
        .frame(minWidth: 460, minHeight: 520)
        .task { load() }
    }

    // MARK: Geometrie

    private func fit(in size: CGSize) -> CGRect {
        let s = min(size.width / pixels.width, size.height / pixels.height)
        let w = pixels.width * s, h = pixels.height * s
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func frame(in ir: CGRect) -> CGRect {
        CGRect(x: ir.minX + rect.minX * ir.width, y: ir.minY + rect.minY * ir.height,
               width: rect.width * ir.width, height: rect.height * ir.height)
    }

    private func corner(_ i: Int, in f: CGRect) -> CGPoint {
        switch i {
        case 0: CGPoint(x: f.minX, y: f.minY)
        case 1: CGPoint(x: f.maxX, y: f.minY)
        case 2: CGPoint(x: f.minX, y: f.maxY)
        default: CGPoint(x: f.maxX, y: f.maxY)
        }
    }

    private func clamp(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }

    // MARK: Gesten

    private func moveGesture(_ ir: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("crop"))
            .onChanged { g in
                if start == nil { start = rect }
                guard let s = start else { return }
                let dx = g.translation.width / ir.width, dy = g.translation.height / ir.height
                rect.origin.x = min(1 - s.width, max(0, s.minX + dx))
                rect.origin.y = min(1 - s.height, max(0, s.minY + dy))
            }
            .onEnded { _ in start = nil }
    }

    private func cornerGesture(_ i: Int, _ ir: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("crop"))
            .onChanged { g in
                if start == nil { start = rect }
                guard let s = start else { return }
                // gegenüberliegende Ecke bleibt stehen
                let right = (i == 1 || i == 3), bottom = (i == 2 || i == 3)
                let ox = right ? s.minX : s.maxX, oy = bottom ? s.minY : s.maxY
                let px = clamp((g.location.x - ir.minX) / ir.width), py = clamp((g.location.y - ir.minY) / ir.height)
                let sx: CGFloat = right ? 1 : -1, sy: CGFloat = bottom ? 1 : -1
                var w = max(minSize, (px - ox) * sx), h = max(minSize, (py - oy) * sy)
                w = min(w, sx > 0 ? 1 - ox : ox); h = min(h, sy > 0 ? 1 - oy : oy)
                if let r = ratio {
                    let k = pixels.height / pixels.width * r   // h = w / k
                    let hw = w / k
                    if hw <= h { h = hw } else { w = h * k }
                    if h < minSize { h = minSize; w = h * k }
                    if w > (sx > 0 ? 1 - ox : ox) { w = sx > 0 ? 1 - ox : ox; h = w / k }
                }
                rect = CGRect(x: sx > 0 ? ox : ox - w, y: sy > 0 ? oy : oy - h, width: w, height: h)
            }
            .onEnded { _ in start = nil }
    }

    /// Passt den Ausschnitt an das gewählte Seitenverhältnis an (um die Mitte, so groß wie möglich).
    private func applyLock() {
        guard let r = ratio else { return }
        let k = pixels.height / pixels.width * r   // normiert: w / h = k
        var w = rect.width, h = w / k
        if h > rect.height { h = rect.height; w = h * k }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        rect = CGRect(x: min(1 - w, max(0, c.x - w / 2)), y: min(1 - h, max(0, c.y - h / 2)), width: w, height: h)
    }

    // MARK: Laden / Speichern

    private func load() {
        guard let data = item.coverData, let img = PlatformImage(data: data), let px = ImageTools.pixelSize(data) else {
            failed = true; return
        }
        image = img
        pixels = CGSize(width: max(1, px.width), height: max(1, px.height))
    }

    private func apply() {
        guard let data = item.coverData else { return }
        let full = rect.width > 0.995 && rect.height > 0.995
        if !full, let d = CoverImage.crop(data, area: rect) { item.coverData = d }
        dismiss()
    }
}
