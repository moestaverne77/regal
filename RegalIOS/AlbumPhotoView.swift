import SwiftUI
import UIKit
import Vision

/// Erkennung einer LP oder CD per Foto: erst das Cover, bei Bedarf zusätzlich die Rückseite (Titel, Katalognummer, Strichcode).
/// Die Texterkennung läuft auf dem Gerät. Nur die erkannten Suchbegriffe gehen an Discogs und MusicBrainz.
struct AlbumPhotoView: View {
    enum Side { case front, back }

    let kind: MediaKind
    /// Gewählter Treffer wird übernommen (Hinzufügen oder Wunschliste, je nach Aufrufer).
    let onPick: (ItemDraft) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var handle = CardScannerView.Handle()
    @State private var side: Side = .front
    @State private var shooting = true
    @State private var working = false
    @State private var failed = false
    @State private var results: [ItemDraft] = []
    @State private var frontLines: [AlbumRecognizer.Line] = []
    @State private var lastTexts: [String] = []
    @State private var boldTitles: [String] = []
    @State private var artistHint: String?
    @State private var adding: UUID?
    @State private var missed = false

    var body: some View {
        NavigationStack {
            Group {
                if shooting { camera } else { resultList }
            }
            .navigationTitle(side == .front ? String(localized: "Cover fotografieren") : String(localized: "Rückseite fotografieren"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
    }

    private var camera: some View {
        ZStack(alignment: .bottom) {
            CardScannerView(handle: handle).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(failed ? String(localized: "Das Foto konnte nicht aufgenommen werden. Prüfe den Kamera-Zugriff in den iOS-Einstellungen.")
                     : missed ? String(localized: "Nichts gefunden. Näher heran, Spiegelungen vermeiden und noch einmal aufnehmen.")
                     : side == .front ? String(localized: "Das ganze Cover ins Bild legen, ruhig halten und aufnehmen")
                     : String(localized: "Die Rückseite ins Bild legen, sodass Titel, Katalognummer und Strichcode lesbar sind"))
                    .font(.headline).multilineTextAlignment(.center)
                    .padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                Button { Task { await capture() } } label: {
                    Label("Foto aufnehmen", systemImage: "camera.circle.fill").font(.headline)
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .background(.tint, in: Capsule()).foregroundStyle(.white)
                }
                .disabled(working)
                if !results.isEmpty {
                    Button("Zurück zu den Treffern") { shooting = false }
                        .padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: Capsule())
                }
            }
            .padding(.bottom, 30).padding(.horizontal)
            if working {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large)
                    Text(side == .front ? "Cover wird gelesen …" : "Rückseite wird gelesen …").font(.headline)
                }
                .padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear { handle.start() }
        .onDisappear { handle.stop() }
    }

    private var resultList: some View {
        List {
            if results.isEmpty {
                Section {
                    Text("Keine Treffer. Fotografiere die Rückseite: Titel, Katalognummer und Strichcode helfen bei alten Platten.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Treffer – tippe auf die richtige Platte") {
                    ForEach(results) { d in
                        Button { Task { adding = d.id; await onPick(d); adding = nil } } label: { row(d) }
                            .buttonStyle(.plain).disabled(adding != nil)
                    }
                }
            }
            Section {
                if side == .front {
                    Button("Nichts dabei? Rückseite fotografieren", systemImage: "arrow.triangle.2.circlepath.camera") {
                        side = .back; missed = false; shooting = true
                    }
                } else {
                    Button("Cover noch einmal fotografieren", systemImage: "camera") { side = .front; missed = false; shooting = true }
                }
            }
            if !boldTitles.isEmpty {
                Section("Als Titel gelesen (fett)") {
                    Text(boldTitles.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if !lastTexts.isEmpty {
                Section("Erkannter Text") {
                    Text(lastTexts.prefix(14).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func row(_ d: ItemDraft) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: d.coverURL) { phase in
                if let image = phase.image { image.resizable().scaledToFill() } else { Image(systemName: d.kind.symbol).foregroundStyle(.secondary) }
            }
            .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title).lineLimit(2)
                Text([d.creator, d.year.map(String.init) ?? "", d.publisher].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if !d.source.isEmpty { Text(d.source).font(.caption2).foregroundStyle(.tertiary) }
            }
            Spacer()
            if adding == d.id { ProgressView() } else { Image(systemName: "plus.circle").foregroundStyle(Color.accentColor) }
        }
    }

    private func capture() async {
        guard !working else { return }
        working = true
        defer { working = false }
        guard let photo = await handle.takePhoto() else { failed = true; return }
        failed = false
        let lines = await AlbumRecognizer.lines(photo)
        lastTexts = lines.map(\.text)
        boldTitles = side == .back ? AlbumRecognizer.boldTitles(lines) : []
        let found: [ItemDraft]
        switch side {
        case .front:
            frontLines = lines
            found = await AlbumRecognizer.findFront(lines, photo: photo, kind: kind)
            artistHint = AlbumRecognizer.artistGuess(lines)
        case .back:
            found = await AlbumRecognizer.findBack(lines, kind: kind, artistHint: artistHint, frontLines: frontLines)
        }
        // Treffer beider Aufnahmen zusammenführen, die neuen zuerst.
        var merged: [ItemDraft] = [], seen = Set<String>()
        // Rückseite ist aussagekräftiger als das Cover: gibt es dort Treffer, ersetzen sie die vom Cover.
        for d in (side == .back && !found.isEmpty ? found : found + results) {
            let key = d.discogsID.map { "d\($0)" } ?? "\(d.title.lowercased())|\(d.creator.lowercased())|\(d.year ?? 0)"
            if seen.insert(key).inserted { merged.append(d) }
        }
        if found.isEmpty && side == .front && results.isEmpty { missed = false }
        results = Array(merged.prefix(15))
        missed = found.isEmpty && results.isEmpty
        shooting = missed
        if !missed { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        if found.isEmpty && !results.isEmpty { shooting = false }
    }
}

/// Texterkennung und Suche für LP- und CD-Fotos.
enum AlbumRecognizer {
    /// `stroke` ist die mittlere Strichstärke in Pixeln – daran wird fette Schrift erkannt.
    struct Line { var text: String; var top: CGFloat; var height: CGFloat; var left: CGFloat = 0; var stroke: CGFloat = 0 }

    // MARK: Text lesen

    static func lines(_ photo: UIImage) async -> [Line] {
        await Task.detached(priority: .userInitiated) { linesSync(photo) }.value
    }

    /// Liest das Foto ganz und zusätzlich in vier überlappenden Ausschnitten. Kleiner Text (Katalognummer, Kleingedrucktes)
    /// wird so deutlich besser erkannt als bei einem einzigen Durchgang über das verkleinerte Gesamtbild.
    private static func linesSync(_ photo: UIImage) -> [Line] {
        let maxSide: CGFloat = 3000
        let scale = min(1, maxSide / max(photo.size.width, photo.size.height))
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let upright = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
        guard let cg = upright.cgImage else { return [] }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        // Bereiche in Bruchteilen des Bildes: ganz, dann 2×2 mit 20 % Überlappung.
        let regions: [CGRect] = [
            CGRect(x: 0, y: 0, width: 1, height: 1),
            CGRect(x: 0, y: 0, width: 0.6, height: 0.6), CGRect(x: 0.4, y: 0, width: 0.6, height: 0.6),
            CGRect(x: 0, y: 0.4, width: 0.6, height: 0.6), CGRect(x: 0.4, y: 0.4, width: 0.6, height: 0.6)
        ]
        var all: [[Line]] = Array(repeating: [], count: regions.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: regions.count) { i in
            let r = regions[i]
            let crop = CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h).integral
            guard let part = i == 0 ? cg : cg.cropping(to: crop) else { return }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            req.recognitionLanguages = ["de-DE", "en-US"]
            req.minimumTextHeight = i == 0 ? 0.008 : 0.012
            try? VNImageRequestHandler(cgImage: part).perform([req])
            let found: [Line] = (req.results ?? []).compactMap { o in
                guard let c = o.topCandidates(1).first else { return nil }
                let t = c.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { return nil }
                let b = o.boundingBox
                // Koordinaten zurück ins Gesamtbild (Ursprung oben links, 0…1).
                return Line(text: t, top: r.minY + (1 - b.maxY) * r.height, height: b.height * r.height,
                            left: r.minX + b.minX * r.width, stroke: strokeWidth(part, box: b))
            }
            lock.lock(); all[i] = found; lock.unlock()
        }
        // Zusammenführen: Zeilen mit gleichem Text an fast gleicher Stelle nur einmal, sonst alle behalten.
        var out: [Line] = all[0]
        for part in all.dropFirst() {
            for l in part {
                let key = l.text.lowercased()
                let dup = out.contains { $0.text.lowercased() == key && abs($0.top - l.top) < 0.04 }
                    || out.contains { $0.text.lowercased().contains(key) && abs($0.top - l.top) < 0.04 }
                if !dup { out.append(l) }
            }
        }
        return out.sorted { $0.top < $1.top }
    }

    // MARK: Fettdruck

    /// Mittlere Strichstärke einer Textzeile: Zeile ausschneiden, Schrift vom Hintergrund trennen (Otsu),
    /// Strichstärke = 2 × Fläche ÷ Umfang der Schrift. Vision selbst liefert keine Schriftstärke.
    private static func strokeWidth(_ image: CGImage, box: CGRect) -> CGFloat {
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let rect = CGRect(x: box.minX * iw, y: (1 - box.maxY) * ih, width: box.width * iw, height: box.height * ih).integral
        guard let crop = image.cropping(to: rect), crop.width > 4, crop.height > 4 else { return 0 }
        let w = crop.width, h = crop.height
        var px = [UInt8](repeating: 0, count: w * h)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return 0 }
        var hist = [Int](repeating: 0, count: 256)
        for v in px { hist[Int(v)] += 1 }
        let total = px.count
        let sum = hist.enumerated().reduce(0.0) { $0 + Double($1.offset * $1.element) }
        var sumB = 0.0, countB = 0, best = 0.0, threshold = 127
        for t in 0..<256 {
            countB += hist[t]
            if countB == 0 { continue }
            if countB == total { break }
            sumB += Double(t * hist[t])
            let mB = sumB / Double(countB), mF = (sum - sumB) / Double(total - countB)
            let between = Double(countB) * Double(total - countB) * (mB - mF) * (mB - mF)
            if between > best { best = between; threshold = t }
        }
        // Schrift ist die kleinere der beiden Gruppen (dunkel auf hell oder hell auf dunkel).
        let dark = px.reduce(0) { $0 + (Int($1) <= threshold ? 1 : 0) }
        let inkIsDark = dark * 2 <= total
        let ink = px.map { (Int($0) <= threshold) == inkIsDark }
        var area = 0, edge = 0
        for y in 0..<h {
            for x in 0..<w where ink[y * w + x] {
                area += 1
                if x == 0 || !ink[y * w + x - 1] { edge += 1 }
                if x == w - 1 || !ink[y * w + x + 1] { edge += 1 }
                if y == 0 || !ink[(y - 1) * w + x] { edge += 1 }
                if y == h - 1 || !ink[(y + 1) * w + x] { edge += 1 }
            }
        }
        return edge == 0 ? 0 : 2 * CGFloat(area) / CGFloat(edge)
    }

    private static let creditWords = ["komponist", "bearbeiter", "text:", "dirigent", "chor", "orchester", "volkslied", "volksweise", "cembalo", "gruppe", "regie",
                                      "veb", "made in", "verpackung", "gestaltung", "foto", "druck", "seite", "side", "produced", "written", "arranged",
                                      "conductor", "mikrorillen", "schallplatten", "berlin ddr", "berlinddr", "stereo"]

    private static func isCredit(_ s: String) -> Bool {
        let low = s.lowercased()
        return low.contains(":") || creditWords.contains { low.contains($0) }
    }

    /// Die fett gedruckten Zeilen (auf Rückseiten sind das die Liedtitel). Mehrzeilige Titel derselben Spalte werden verbunden.
    static func boldTitles(_ lines: [Line]) -> [String] {
        let strokes = lines.map(\.stroke).filter { $0 > 0 }.sorted()
        guard strokes.count >= 5 else { return [] }
        // Die Mehrheit ist normale Schrift (Komponist, Dirigent …): deren Median ist der Maßstab.
        let median = strokes[strokes.count / 2]
        var bold = lines.filter { $0.stroke >= median * 1.2 && letters($0.text) >= 3 && !isCredit($0.text) }.sorted { $0.top < $1.top }
        // Die riesige Überschrift (Albumtitel in Schmuckschrift) ist kein Liedtitel und wird oft falsch gelesen.
        let heights = bold.map(\.height).sorted()
        if !heights.isEmpty { bold.removeAll { $0.height > heights[heights.count / 2] * 2.2 } }
        var used = Set<Int>(), titles: [String] = [], seen = Set<String>()
        for i in bold.indices where !used.contains(i) {
            var last = bold[i], text = bold[i].text
            for j in bold.indices where j > i && !used.contains(j) {
                let next = bold[j]
                guard abs(next.left - last.left) < 0.03, next.top - last.top < last.height * 1.9, next.top > last.top else { continue }
                text = text.hasSuffix("-") ? String(text.dropLast()) + next.text : text + " " + next.text
                used.insert(j); last = next
            }
            let t = trackTitle(text)
            if letters(t) >= 3, t.count <= 90, seen.insert(t.lowercased()).inserted { titles.append(t) }
        }
        return titles
    }

    // MARK: Textähnlichkeit

    private static func tokens(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 }
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }; if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count { cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) }
            prev = cur
        }
        return prev[b.count]
    }

    /// Anteil der Wörter von Titel und Interpret des Treffers, die (mit Tippfehlertoleranz) im gelesenen Text vorkommen.
    static func textScore(_ d: ItemDraft, lines: [Line]) -> Double {
        let seen = Set(lines.flatMap { tokens($0.text) })
        func hit(_ w: String) -> Bool { seen.contains { distance($0, w) <= max(1, w.count / 4) } }
        let t = tokens(d.title)
        guard !t.isEmpty else { return 0 }
        let titleScore = Double(t.filter(hit).count) / Double(t.count)
        let c = tokens(d.creator)
        let creatorScore = c.isEmpty ? 0 : Double(c.filter(hit).count) / Double(c.count)
        return titleScore * 0.8 + creatorScore * 0.2
    }

    /// Behält nur Treffer, die zum gelesenen Text passen (wenn es solche gibt), und sortiert sie danach; die Reihenfolge davor bleibt bei Gleichstand.
    static func filterByText(_ list: [ItemDraft], lines: [Line]) -> [ItemDraft] {
        let scored = list.map { ($0, textScore($0, lines: lines)) }
        let good = scored.filter { $0.1 >= 0.5 }
        let base = good.isEmpty ? scored : good
        return base.enumerated().sorted { ($0.element.1, -Double($0.offset)) > ($1.element.1, -Double($1.offset)) }.map(\.element.0)
    }

    private static func letters(_ s: String) -> Int { s.filter(\.isLetter).count }

    // MARK: Vorderseite

    /// Die größten Textzeilen in Lesereihenfolge: meist Interpret und Albumtitel.
    private static func bigLines(_ lines: [Line]) -> [Line] {
        let noise: Set<String> = ["stereo", "mono", "eterna", "amiga", "litera", "nova", "pool", "lp", "hifi", "hi-fi"]
        let candidates = lines.filter { letters($0.text) >= 3 && $0.text.count <= 60 && !noise.contains($0.text.lowercased().trimmingCharacters(in: .whitespaces)) }
        let big = candidates.sorted { $0.height > $1.height }.prefix(5)
        return big.sorted { $0.top < $1.top }
    }

    static func artistGuess(_ lines: [Line]) -> String? { bigLines(lines).first?.text }

    static func frontQueries(_ lines: [Line]) -> [String] {
        let big = bigLines(lines).map { clean($0.text) }.filter { !$0.isEmpty }
        var q: [String] = []
        // Mehrzeiliger Titel, auch mit Trennstrich am Zeilenende („Weihnachts-“ + „zeit“).
        let raw = bigLines(lines).map { $0.text.trimmingCharacters(in: .whitespaces) }
        var joined = ""
        for t in raw { joined += joined.hasSuffix("-") ? String(joined.dropLast()) + t.lowercased() : (joined.isEmpty ? "" : " ") + t }
        let whole = clean(joined)
        if big.count >= 2 { q.append(whole) }
        if big.count >= 2 { q.append(big[0] + " " + big[1]) }
        if big.count >= 3 { q.append(big[1] + " " + big[2]); q.append(big[0] + " " + big[2]); q.append(big.prefix(3).joined(separator: " ")) }
        q += big.prefix(3)
        var seen = Set<String>()
        return q.filter { seen.insert($0.lowercased()).inserted }.prefix(7).map { $0 }
    }

    static func findFront(_ lines: [Line], photo: UIImage, kind: MediaKind) async -> [ItemDraft] {
        var found: [ItemDraft] = [], seen = Set<String>()
        // Katalognummer auf dem Cover (z. B. „ETERNA 8 26 101“) ist bei alten Platten der sicherste Treffer.
        for cat in backSignals(lines).catalogNumbers.prefix(3) {
            for d in await LookupService().musicByCatalog(cat) {
                let key = d.discogsID.map { "d\($0)" } ?? "\(d.title.lowercased())|\(d.creator.lowercased())"
                if seen.insert(key).inserted { found.append(d) }
            }
        }
        for q in frontQueries(lines) {
            for d in await LookupService().search(q, kind: kind) {
                let key = d.discogsID.map { "d\($0)" } ?? "\(d.title.lowercased())|\(d.creator.lowercased())"
                if seen.insert(key).inserted { found.append(d) }
            }
            if found.count >= 12 { break }
        }
        let ranked = await rankByCover(photo: photo, drafts: Array(found.prefix(30)))
        return filterByText(ranked, lines: lines)
    }

    /// Ordnet die Treffer nach Ähnlichkeit ihres Covers mit dem Foto (Vision-Bildabdruck, auf dem Gerät).
    private static func rankByCover(photo: UIImage, drafts: [ItemDraft]) async -> [ItemDraft] {
        let withCover = drafts.filter { $0.coverURL != nil }
        guard withCover.count > 1, let cg = CardRanker.prepared(photo, cropToCard: true), let mine = featurePrint(cg) else { return drafts }
        let top = Array(withCover.prefix(10))
        var scores: [UUID: Float] = [:]
        await withTaskGroup(of: (UUID, Float?).self) { group in
            for d in top {
                group.addTask {
                    guard let url = d.coverURL, let data = await LookupService().coverData(from: url),
                          let img = UIImage(data: data)?.cgImage, let fp = featurePrint(img) else { return (d.id, nil) }
                    var dist: Float = 0
                    do { try mine.computeDistance(&dist, to: fp) } catch { return (d.id, nil) }
                    return (d.id, dist)
                }
            }
            for await (id, s) in group { if let s { scores[id] = s } }
        }
        let ranked = top.sorted { (scores[$0.id] ?? .greatestFiniteMagnitude) < (scores[$1.id] ?? .greatestFiniteMagnitude) }
        let ids = Set(ranked.map(\.id))
        return ranked + drafts.filter { !ids.contains($0.id) }
    }

    private static func featurePrint(_ cg: CGImage) -> VNFeaturePrintObservation? {
        let req = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        return req.results?.first
    }

    // MARK: Rückseite

    struct BackSignals { var barcodes: [String] = []; var catalogNumbers: [String] = []; var tracks: [String] = [] }

    static func backSignals(_ lines: [Line]) -> BackSignals {
        var s = BackSignals()
        var used = Set<Int>()
        for (i, l) in lines.enumerated() {
            let digits = l.text.filter(\.isNumber)
            let nonDigit = l.text.filter { !$0.isNumber && !$0.isWhitespace && $0 != "-" }
            if (digits.count == 12 || digits.count == 13) && nonDigit.count <= 1 { s.barcodes.append(digits); used.insert(i); continue }
            let found = catalogNumbers(in: l.text)
            if !found.isEmpty { s.catalogNumbers += found; if letters(l.text) <= 6 { used.insert(i) } }
        }
        var seenCat = Set<String>()
        s.catalogNumbers = s.catalogNumbers.filter { seenCat.insert($0.uppercased()).inserted }.prefix(4).map { $0 }
        // Fett gedruckte Zeilen sind die Titel. Nur wenn kein Fettdruck erkennbar ist, zählt der übrige Text.
        let bold = boldTitles(lines)
        if bold.count >= 2 { s.tracks = Array(bold.prefix(14)); return s }
        var seenTrack = Set<String>()
        var titles: [(Int, String, CGFloat)] = []
        for (i, l) in lines.enumerated() where !used.contains(i) {
            if isCredit(l.text) { continue }
            let t = trackTitle(l.text)
            guard letters(t) >= 3, t.count <= 50, seenTrack.insert(t.lowercased()).inserted else { continue }
            titles.append((i, t, l.height))
        }
        // Bei vielen Zeilen gelten die größeren (Titel statt Kleingedrucktem) und die Lesereihenfolge bleibt erhalten.
        if titles.count > 14 {
            let cut = titles.map(\.2).sorted(by: >)[13]
            titles = titles.filter { $0.2 >= cut }
        }
        s.tracks = titles.prefix(14).map(\.1)
        return s
    }

    private static func catalogNumbers(in text: String) -> [String] {
        let patterns = [
            #"\b\d\s?\d{2}\s?\d{3}\b"#,                                   // Amiga/DDR: 8 55 348
            #"\b\d\.\d{5}\s?[A-Z]{1,3}\b"#,                                // Teldec: 6.25070 BL
            #"\b[A-Z]{1,4}[\s\-.]?\d{3,6}(?:[\s\-./]\d{1,4})?\b"#          // ST-11593, LC 0194
        ]
        var out: [String] = []
        let upper = text.uppercased()
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p) else { continue }
            for m in re.matches(in: upper, range: NSRange(upper.startIndex..., in: upper)) {
                if let r = Range(m.range, in: upper) {
                    let c = String(upper[r]).trimmingCharacters(in: .whitespaces)
                    // TGL (DDR-Norm), Ag (Druckgenehmigung) und LC (Labelcode) sind keine Katalognummern.
                    if ["TGL", "AG", "LC"].contains(where: { c.hasPrefix($0) }) { continue }
                    if c.filter(\.isNumber).count >= 4 && !c.hasPrefix("19") && !c.hasPrefix("20") || c.contains(where: \.isLetter) { out.append(c) }
                }
            }
        }
        return out
    }

    /// Entfernt Nummerierung wie „1.“, „A1“ oder „B 2 –“ am Zeilenanfang und Laufzeiten am Ende.
    private static func trackTitle(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: #"^\s*[A-D]?\s?\d{1,2}[\.\):\-–]?\s+"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+\(?\d{1,2}[:'.]\d{2}\)?\s*$"#, with: "", options: .regularExpression)
        return clean(t)
    }

    static func findBack(_ lines: [Line], kind: MediaKind, artistHint: String?, frontLines: [Line]) async -> [ItemDraft] {
        let s = backSignals(lines)
        var found: [ItemDraft] = [], seen = Set<String>()
        func add(_ list: [ItemDraft]) {
            for d in list {
                let key = d.discogsID.map { "d\($0)" } ?? "\(d.title.lowercased())|\(d.creator.lowercased())|\(d.year ?? 0)"
                if seen.insert(key).inserted { found.append(d) }
            }
        }
        for code in s.barcodes.prefix(2) where found.count < 8 { add(await LookupService().search(code, kind: kind)) }
        for cat in s.catalogNumbers where found.count < 10 { add(await LookupService().musicByCatalog(cat)) }
        // Ein Titel (meist der erste) heißt oft wie das ganze Album.
        for title in s.tracks.prefix(3) where title.count >= 8 { add(await LookupService().musicByTitle(title)) }
        if found.count < 10 { add(await LookupService().musicByTracks(s.tracks, artist: nil)) }
        // Treffer mit den gelesenen Titeln vergleichen: die mit den meisten übereinstimmenden Titeln nach vorn.
        guard !s.tracks.isEmpty, !found.isEmpty else { return filterByText(found, lines: lines) }
        // Verglichen wird mit allem Gelesenen, nicht nur mit den fetten Zeilen – falls der Fettdruck nicht erkannt wurde.
        let read = Set((s.tracks + lines.map(\.text)).map(HitFinder.normalize).filter { $0.count >= 4 })
        var scores: [UUID: Int] = [:]
        for d in filterByText(found, lines: lines).prefix(8) {
            guard let list = await TrackList.fetch(discogsID: d.discogsID, barcode: d.barcode, title: d.title, creator: d.creator) else { continue }
            let titles = Set(TrackList.decode(list).map { HitFinder.normalize($0.title) })
            // Kleine Lesefehler zulassen; lange Titel dürfen auf zwei Zeilen verteilt sein (dann passt der Anfang).
            scores[d.id] = titles.filter { t in
                t.count >= 4 && read.contains { r in distance(r, t) <= t.count / 6 || (r.count >= 10 && t.hasPrefix(r)) }
            }.count
        }
        let best = scores.values.max() ?? 0
        let byTracks = found.enumerated().sorted { (scores[$0.element.id] ?? -1, -$0.offset) > (scores[$1.element.id] ?? -1, -$1.offset) }.map(\.element)
        // Mindestens zwei übereinstimmende Titel: dann nur diese Treffer zeigen.
        if best >= 2 { return byTracks.filter { (scores[$0.id] ?? 0) >= max(2, best / 2) } }
        return filterByText(byTracks, lines: lines)
    }

    private static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n.,;:-–—|*•\"'()[]"))
    }
}
