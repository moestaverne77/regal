import SwiftData
import SwiftUI

/// Hit-Finder: Zu einem Künstler die Alben finden, die möglichst viele seiner bekanntesten Titel enthalten.
/// Für Einsteiger, die eine LP oder CD mit den meisten Hits suchen. Läuft auf Mac und iPhone.
struct HitFinderView: View {
    enum Sorting: String, CaseIterable, Identifiable {
        case most, compact
        var id: String { rawValue }
        var label: String { self == .most ? String(localized: "Meiste Hits") : String(localized: "Kompakt") }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let items: [Item]
    /// Als eigener Bildschirm (Seitenleiste) statt als Blatt.
    var embedded = false
    @State private var query: String
    @State private var artists: [HitFinder.Artist] = []
    @State private var songs: [HitFinder.Song] = []
    @State private var result: HitFinder.Result?
    @State private var working = false
    @State private var progress: (Int, Int) = (0, 0)
    @State private var failed = false
    @State private var hideLive = true
    @State private var sorting: Sorting = .most
    @State private var kind: MediaKind = .lp
    @State private var added = Set<Int>()
    @State private var expanded: Int?
    @State private var run = 0

    init(items: [Item], artist: String = "", embedded: Bool = false) {
        self.items = items
        self.embedded = embedded
        _query = State(initialValue: artist)
    }

    /// Häufige Interpreten aus dem Regal als Schnellwahl.
    private var favorites: [String] {
        let counts = Dictionary(grouping: items.filter { ($0.kind == .lp || $0.kind == .cd) && !$0.creator.isEmpty }, by: \.creator)
        return counts.sorted { $0.value.count > $1.value.count }.prefix(6).map(\.key)
    }

    private func owns(_ album: HitFinder.Album) -> Bool {
        guard let r = result else { return false }
        let t = HitFinder.normalize(album.title), c = HitFinder.normalize(r.artist.name)
        return items.contains { $0.isOwned && HitFinder.normalize($0.title) == t && HitFinder.normalize($0.creator) == c }
    }

    private var shown: [HitFinder.Album] {
        guard let r = result else { return [] }
        var list = r.albums.filter { !(hideLive && $0.isLive) }
        if sorting == .compact { list.sort { ($0.quota, $0.matched.count) > ($1.quota, $1.matched.count) } }
        return Array(list.prefix(15))
    }

    var body: some View {
        if embedded { list } else {
            NavigationStack {
                list
                    .navigationTitle("Hit-Finder")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            }
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 600)
            #endif
        }
    }

    private var list: some View {
            List {
                Section {
                    HStack {
                        TextField("Künstler, Band oder Titel", text: $query).onSubmit { Task { await search() } }
                        Button("Suchen", systemImage: "magnifyingglass") { Task { await search() } }
                            .labelStyle(.iconOnly).disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || working)
                    }
                    if !favorites.isEmpty && result == nil && artists.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(favorites, id: \.self) { f in Button(f) { query = f; Task { await search() } }.buttonStyle(.bordered) } }
                        }
                    }
                } footer: {
                    Text("Findet Alben, auf denen möglichst viele der bekanntesten Titel eines Künstlers vorkommen, zum Beispiel Best-of-Alben. Die Daten kommen von Deezer, übertragen wird nur dein Suchbegriff.")
                }

                if (artists.count > 1 || (!songs.isEmpty && !artists.isEmpty)) && result == nil && !working {
                    Section("Meintest du …") {
                        ForEach(artists) { a in Button { Task { await analyse(a) } } label: { Label(a.name, systemImage: "person.crop.circle") } }
                    }
                }
                if !songs.isEmpty && result == nil && !working {
                    Section("Songs") {
                        ForEach(songs) { s in
                            Button { Task { await analyse(s.artist, focus: s.title) } } label: {
                                Label { VStack(alignment: .leading) { Text(s.title); Text(s.artist.name).font(.caption).foregroundStyle(.secondary) } }
                                    icon: { Image(systemName: "music.note") }
                            }
                        }
                    }
                }

                if working {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: progress.1 == 0 ? nil : Double(progress.0), total: Double(max(progress.1, 1)))
                            Text(progress.1 == 0 ? String(localized: "Suche bekannte Titel …") : String(localized: "Prüfe Alben: \(progress.0) von \(progress.1)"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if failed {
                    Section { ContentUnavailableView("Nichts gefunden", systemImage: "music.note.list",
                                                     description: Text("Prüfe die Schreibweise oder die Internetverbindung.")) }
                }

                if let r = result, !working {
                    Section {
                        Text("\(r.artist.name): \(r.hits.count) bekannte Titel verglichen")
                        if let f = r.focus { Label("Gesucht: \(f)", systemImage: "magnifyingglass").font(.callout) }
                        Picker("Sortierung", selection: $sorting) { ForEach(Sorting.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                        Toggle("Live-Alben ausblenden", isOn: $hideLive)
                        Picker("Als Wunsch merken als", selection: $kind) { Text("LP").tag(MediaKind.lp); Text("CD").tag(MediaKind.cd) }.pickerStyle(.segmented)
                    }
                    Section {
                        if shown.isEmpty { Text("Keine passenden Alben.").foregroundStyle(.secondary) }
                        ForEach(shown) { album in row(album, r) }
                    } header: { Text("Alben mit den meisten Hits") }
                }
            }
            .task { if !query.isEmpty && result == nil { await search() } }
    }

    private func row(_ album: HitFinder.Album, _ r: HitFinder.Result) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                AsyncImage(url: album.cover) { $0.resizable().scaledToFill() } placeholder: { Rectangle().fill(.quaternary) }
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.title).lineLimit(2).font(.headline)
                    Text([album.year.map(String.init) ?? "", String(localized: "\(album.tracks.count) Titel"),
                          album.isCompilation ? String(localized: "Sampler") : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    Label("\(album.matched.count) von \(r.hits.count) Hits", systemImage: "star.fill")
                        .font(.callout.weight(.semibold)).foregroundStyle(.orange)
                    if album.hasFocus, let f = r.focus { Label("enthält „\(f)“", systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(.green) }
                }
                Spacer(minLength: 0)
            }
            if expanded == album.id {
                let missing = r.hits.indices.filter { !album.matched.contains($0) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enthaltene Hits").font(.caption.bold())
                    Text(album.matched.map { r.hits[$0] }.joined(separator: " · ")).font(.caption)
                    if !missing.isEmpty {
                        Text("Fehlen").font(.caption.bold()).padding(.top, 4)
                        Text(missing.prefix(12).map { r.hits[$0] }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Button(expanded == album.id ? "Weniger" : "Details") { expanded = expanded == album.id ? nil : album.id }
                Spacer()
                if let u = HitFinder.discogsURL(artist: r.artist.name, album: album.title) {
                    Button("Bei Discogs suchen", systemImage: "arrow.up.right.square") { openURL(u) }
                }
                if owns(album) {
                    Label("Im Regal", systemImage: "checkmark").foregroundStyle(.green)
                } else if added.contains(album.id) {
                    Label("Gemerkt", systemImage: "checkmark").foregroundStyle(.secondary)
                } else {
                    Button("Wunschliste", systemImage: "heart") { wish(album, r) }
                }
            }
            .font(.callout).buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    // MARK: Aktionen

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        working = true; failed = false; result = nil; artists = []; songs = []; progress = (0, 0)
        async let a = HitFinder.searchArtists(q)
        async let s = HitFinder.searchSongs(q)
        let found = await a, foundSongs = await s
        artists = found; songs = foundSongs
        guard let first = found.first ?? foundSongs.first?.artist else { working = false; failed = true; return }
        // Passt der Künstlername genau, direkt auswerten, sonst die Auswahl (Künstler und Songs) zeigen.
        if let f = found.first, HitFinder.normalize(f.name) == HitFinder.normalize(q) { await analyse(f) }
        else if found.count == 1 && foundSongs.isEmpty { await analyse(first) }
        else { working = false }
    }

    private func analyse(_ artist: HitFinder.Artist, focus: String? = nil) async {
        working = true; failed = false; result = nil; progress = (0, 0); added = []; expanded = nil
        run += 1
        let mine = run
        let r = await HitFinder.analyse(artist, focus: focus) { done, total in Task { @MainActor in if mine == run { progress = (done, total) } } }
        guard mine == run else { return }
        result = r; failed = r == nil || (r?.albums.isEmpty ?? true)
        working = false
    }

    private func wish(_ album: HitFinder.Album, _ r: HitFinder.Result) {
        var d = ItemDraft(title: album.title, kind: kind)
        d.creator = r.artist.name; d.year = album.year; d.coverURL = album.cover; d.source = "Deezer"
        let item = Item.make(from: d, kind: kind, cover: nil)
        item.isWishlist = true
        item.tracklist = TrackList.encode(album.tracks.enumerated().map { .init(position: String($0.offset + 1), title: $0.element, duration: "") })
        context.insert(item)
        added.insert(album.id)
        Task {
            if let url = album.cover, let (data, _) = try? await URLSession.shared.data(from: url), !data.isEmpty { item.coverData = data }
            try? context.save()
        }
    }
}
