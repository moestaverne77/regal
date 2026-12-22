import SwiftData
import SwiftUI

/// Titelliste einer LP oder CD in der Detailansicht: anzeigen, laden, bearbeiten und Hits des Künstlers finden.
struct TrackListSection: View {
    @Bindable var item: Item
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @State private var loading = false
    @State private var message: String?
    @State private var editing = false
    @State private var showHits = false

    private var tracks: [TrackList.Track] { TrackList.decode(item.tracklist) }

    var body: some View {
        Section {
            if tracks.isEmpty {
                Text(loading ? String(localized: "Suche Titelliste …") : String(localized: "Noch keine Titelliste."))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(tracks.enumerated()), id: \.offset) { _, t in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(t.position).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 26, alignment: .trailing)
                        Text(t.title)
                        Spacer(minLength: 8)
                        if !t.duration.isEmpty { Text(t.duration).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                }
            }
            HStack {
                Button(tracks.isEmpty ? "Titelliste laden" : "Neu laden", systemImage: "arrow.down.circle") { Task { await load() } }
                    .disabled(loading)
                Spacer()
                if loading { ProgressView() }
                Button("Bearbeiten", systemImage: "pencil") { editing = true }
            }
            .buttonStyle(.borderless)
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            if !item.creator.isEmpty {
                Button { showHits = true } label: { Label("Alben mit den Hits von \(item.creator)", systemImage: "music.note.list") }
            }
        } header: { Text("Titelliste") } footer: {
            Text("Quelle: Discogs (mit deinem Token) oder MusicBrainz. Die Titel lassen sich auch über die Suche finden.")
        }
        .task {
            guard item.tracklist.isEmpty, TrackList.markTried(item.uid) else { return }
            await load(silent: true)
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                TextEditor(text: $item.tracklist)
                    .font(.callout.monospaced()).padding(.horizontal)
                    .navigationTitle("Titelliste").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { editing = false } } }
                    .safeAreaInset(edge: .bottom) {
                        Text("Eine Zeile je Titel. Optional mit Tabulator: Position, Titel, Dauer.")
                            .font(.caption).foregroundStyle(.secondary).padding(8)
                    }
            }
        }
        .sheet(isPresented: $showHits) { HitFinderView(items: items, artist: item.creator) }
    }

    private func load(silent: Bool = false) async {
        loading = true; message = nil
        let t = await TrackList.fetch(discogsID: item.discogsID, barcode: item.barcode, title: item.title, creator: item.creator)
        loading = false
        if let t { item.tracklist = t }
        else if !silent { message = String(localized: "Keine Titelliste gefunden. Du kannst sie auch selbst eintragen.") }
    }
}
