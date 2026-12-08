import AppKit
import SwiftData
import SwiftUI

/// Bücher (und andere Medien) ohne Strichcode aufnehmen: Buch vor die Kamera halten,
/// die App schneidet es automatisch aus, nutzt das Foto als Cover und liest Titel und Autor vom Bild.
struct PhotoCaptureSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var startAsWishlist = false
    /// Gesetzt: nur ein neues Cover für diesen Artikel aufnehmen (statt ein neues Buch anzulegen).
    var coverFor: Item? = nil
    var onAdded: (Item) -> Void = { _ in }

    @StateObject private var camera = PhotoCaptureModel()
    @State private var title = ""
    @State private var creator = ""
    @State private var kind: MediaKind = .book
    @State private var wishlist = false
    @State private var matches: [ItemDraft] = []
    @State private var picked: ItemDraft?
    @State private var useOnlineCover = false
    @State private var searching = false
    @State private var message: String?
    @State private var addedCount = 0
    @State private var turns = 0
    private let lookup = LookupService()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(coverFor == nil ? String(localized: "Buch fotografieren") : String(localized: "Cover fotografieren")).font(.headline)
                Spacer()
                if camera.devices.count > 1 {
                    Picker("Kamera", selection: Binding(get: { camera.activeDeviceID }, set: { camera.selectCamera($0) })) {
                        ForEach(camera.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                    }.frame(width: 220)
                }
            }
            .padding()
            Divider()
            Group {
                if let result = camera.result { if coverFor == nil { review(result) } else { coverReview(result) } } else if camera.frozen != nil { adjust } else { live }
            }
            Divider()
            footer
        }
        .frame(width: 720, height: 600)
        .background(ScreenFit())
        .task { wishlist = startAsWishlist; await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: camera.result?.lines) { _, lines in
            guard coverFor == nil, let lines else { return }
            title = lines.first ?? ""
            creator = lines.count > 1 ? lines[1] : ""
            matches = []; picked = nil; useOnlineCover = false; message = nil
            Task { await findMatches() }
        }
    }

    // MARK: Live

    private var live: some View {
        VStack(spacing: 10) {
            ZStack {
                Color.black
                switch camera.status {
                case .denied:
                    Text("Kein Zugriff auf die Kamera. Erlaube ihn unter Systemeinstellungen › Datenschutz › Kamera.")
                        .foregroundStyle(.white).multilineTextAlignment(.center).padding()
                case .unavailable:
                    Text("Keine Kamera gefunden.").foregroundStyle(.white)
                default:
                    PhotoPreview(session: camera.session)
                        .aspectRatio(camera.frameAspect, contentMode: .fit)
                        .overlay { QuadOverlay(quad: camera.quad, progress: camera.progress) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack {
                ProgressView(value: camera.progress).frame(width: 140)
                Text(camera.quad == nil ? String(localized: "Halte das Buch ganz ins Bild, möglichst vor ruhigem Hintergrund.")
                     : String(localized: "Buch erkannt – kurz ruhig halten …"))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Manuell aufnehmen", systemImage: "camera.shutter.button") { camera.captureNow() }
                    .help("Bild einfrieren und den Rahmen selbst zurechtziehen")
            }
            if addedCount > 0 { Text("\(addedCount) hinzugefügt").font(.caption).foregroundStyle(.secondary) }
        }
        .padding()
    }

    // MARK: Rahmen von Hand ziehen

    @State private var editQuad: [CGPoint] = []

    private var adjust: some View {
        VStack(spacing: 10) {
            if let f = camera.frozen {
                GeometryReader { geo in
                    let aspect = CGFloat(f.image.width) / CGFloat(f.image.height)
                    let fit = fitted(aspect, in: geo.size)
                    ZStack {
                        Image(decorative: f.image, scale: 1).resizable().frame(width: fit.width, height: fit.height)
                        QuadEditor(quad: $editQuad, size: fit)
                    }
                    .frame(width: fit.width, height: fit.height)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onAppear { editQuad = f.quad }
            }
            HStack {
                Text("Ziehe die vier Ecken auf die Ränder des Buchs.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Abbrechen") { camera.rearm() }
                Button("Ausschneiden", systemImage: "crop") { camera.finishManual(quad: editQuad) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }

    private func fitted(_ aspect: CGFloat, in size: CGSize) -> CGSize {
        size.width / size.height > aspect ? CGSize(width: size.height * aspect, height: size.height)
                                          : CGSize(width: size.width, height: size.width / aspect)
    }

    // MARK: Nur Cover

    private func coverReview(_ result: PhotoResult) -> some View {
        VStack(spacing: 10) {
            Image(decorative: CoverImage.rotate(result.image, turns: turns), scale: 1)
                .resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .shadow(radius: 4, y: 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Button("Links drehen", systemImage: "rotate.left") { turns -= 1 }
                Button("Rechts drehen", systemImage: "rotate.right") { turns += 1 }
            }
            Text("So sieht das neue Cover aus. Passt der Ausschnitt nicht, wähle „Verwerfen“ und nimm es neu auf.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding()
    }

    // MARK: Prüfen

    private func review(_ result: PhotoResult) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack {
                Image(decorative: result.image, scale: 1)
                    .resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .shadow(radius: 4, y: 2)
                if useOnlineCover, let url = picked?.coverURL {
                    Text("Online-Cover: \(url.host ?? "")").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 230)

            Form {
                Picker("Art", selection: $kind) {
                    ForEach(MediaKind.allCases) { Text($0.singular).tag($0) }
                }
                TextField("Titel", text: $title)
                TextField("Autor / Künstler", text: $creator)
                Toggle("Auf die Wunschliste", isOn: $wishlist)

                Section("Erkannter Text – klicken zum Zuweisen") {
                    if result.lines.isEmpty {
                        Text("Kein Text erkannt. Titel und Autor lassen sich oben eintippen.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(result.lines.prefix(8).enumerated()), id: \.offset) { _, line in
                        HStack {
                            Text(line).lineLimit(1)
                            Spacer()
                            Button("Titel") { title = line }.buttonStyle(.borderless)
                            Button("Autor") { creator = line }.buttonStyle(.borderless)
                        }
                    }
                }

                Section("Online abgleichen") {
                    if searching { ProgressView().controlSize(.small) }
                    ForEach(matches.prefix(4)) { m in
                        Button { apply(m) } label: {
                            HStack {
                                Image(systemName: picked?.id == m.id ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading) {
                                    Text(m.title).lineLimit(1)
                                    Text([m.creator, m.year.map(String.init)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                    if picked?.coverURL != nil {
                        Toggle("Online-Cover statt meines Fotos", isOn: $useOnlineCover)
                    }
                    Button("Mit Titel und Autor erneut suchen", systemImage: "magnifyingglass") { Task { await findMatches() } }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
            .formStyle(.grouped)
        }
        .padding()
    }

    private var footer: some View {
        HStack {
            Button("Fertig") { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            if let result = camera.result, let target = coverFor {
                Button("Verwerfen") { turns = 0; camera.rearm() }
                Button("Als Cover übernehmen") {
                    target.coverData = CoverImage.compress(CoverImage.rotate(result.image, turns: turns))
                    try? context.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            } else if camera.result != nil {
                Button("Verwerfen") { camera.rearm() }
                Button("Hinzufügen & nächstes Buch") { Task { await save(close: false) } }
                Button("Hinzufügen") { Task { await save(close: true) } }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty && picked == nil)
            }
        }
        .padding()
    }

    // MARK: Logik

    private func findMatches() async {
        let q = [title, creator].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        guard !q.isEmpty else { return }
        searching = true
        matches = await lookup.search(q, kind: kind)
        searching = false
        if matches.isEmpty { message = String(localized: "Kein Treffer online – das Buch wird mit deinen Angaben und dem Foto angelegt.") }
        else { message = nil }
    }

    private func apply(_ m: ItemDraft) {
        picked = m
        title = m.title
        if !m.creator.isEmpty { creator = m.creator }
        useOnlineCover = false
    }

    private func save(close: Bool) async {
        guard let result = camera.result else { return }
        var draft = picked ?? ItemDraft(title: title, kind: kind)
        draft.title = title.trimmingCharacters(in: .whitespaces)
        draft.creator = creator.trimmingCharacters(in: .whitespaces)
        var cover = CoverImage.compress(result.image)
        if useOnlineCover, let url = picked?.coverURL, let online = await lookup.coverData(from: url) { cover = online }
        let item = Item.make(from: draft, kind: kind, cover: cover)
        item.isWishlist = wishlist
        if item.title.isEmpty { item.title = String(localized: "Ohne Titel") }
        context.insert(item)
        EasterEggs.added(item)
        try? context.save()
        onAdded(item)
        addedCount += 1
        DonationPrompt.shared.registerScan()
        if close { dismiss() } else { camera.rearm() }
    }
}

/// Zeichnet das erkannte Buch-Viereck über das Kamerabild.
private struct QuadOverlay: View {
    let quad: [CGPoint]?
    let progress: Double
    var body: some View {
        GeometryReader { geo in
            if let q = quad, q.count == 4 {
                Path { p in
                    let pts = q.map { CGPoint(x: $0.x * geo.size.width, y: (1 - $0.y) * geo.size.height) }
                    p.move(to: pts[0]); pts.dropFirst().forEach { p.addLine(to: $0) }; p.closeSubpath()
                }
                .stroke(progress >= 1 ? Color.green : Color.yellow, lineWidth: 3)
                .animation(.easeOut(duration: 0.1), value: q)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Vier Ziehpunkte auf dem eingefrorenen Bild. Die Punkte sind normiert (Ursprung unten links).
private struct QuadEditor: View {
    @Binding var quad: [CGPoint]
    let size: CGSize

    private func screen(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height) }

    var body: some View {
        ZStack {
            if quad.count == 4 {
                Path { p in
                    let pts = quad.map(screen)
                    p.move(to: pts[0]); pts.dropFirst().forEach { p.addLine(to: $0) }; p.closeSubpath()
                }
                .stroke(Color.yellow, lineWidth: 3)
                ForEach(0..<4, id: \.self) { i in
                    Circle().fill(.yellow).frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5))
                        .contentShape(Circle().inset(by: -8))
                        .position(screen(quad[i]))
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("quadSpace")).onChanged { v in
                            quad[i] = CGPoint(x: min(1, max(0, v.location.x / size.width)),
                                              y: min(1, max(0, 1 - v.location.y / size.height)))
                        })
                }
            }
        }
        .coordinateSpace(name: "quadSpace")
        .frame(width: size.width, height: size.height)
    }
}
