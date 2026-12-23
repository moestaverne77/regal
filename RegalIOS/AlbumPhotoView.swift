import SwiftUI
import UIKit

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
        guard let image = photo.jpegData(compressionQuality: 0.92).flatMap(AlbumRecognizer.load) else { failed = true; return }
        let lines = await AlbumRecognizer.lines(image)
        lastTexts = lines.map(\.text)
        boldTitles = side == .back ? AlbumRecognizer.boldTitles(lines) : []
        let found: [ItemDraft]
        switch side {
        case .front:
            frontLines = lines
            found = await AlbumRecognizer.findFront(lines, photo: image, kind: kind)
            artistHint = AlbumRecognizer.artistGuess(lines)
        case .back:
            found = await AlbumRecognizer.findBack(lines, kind: kind, artistHint: artistHint, frontLines: frontLines)
        }
        if found.isEmpty && side == .front && results.isEmpty { missed = false }
        results = AlbumRecognizer.combine(new: found, old: results, fromBack: side == .back)
        missed = found.isEmpty && results.isEmpty
        shooting = missed
        if !missed { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        if found.isEmpty && !results.isEmpty { shooting = false }
    }
}
