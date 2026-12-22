import Foundation

/// Hit-Finder: findet zu einem Künstler die Alben, die möglichst viele seiner bekanntesten Titel enthalten.
/// Quelle ist die öffentliche Deezer-API (ohne Schlüssel): Top-Titel, Alben und Titellisten.
enum HitFinder {
    struct Artist: Identifiable, Hashable, Decodable {
        let id: Int
        let name: String
        let picture_medium: String?
        var picture: URL? { picture_medium.flatMap(URL.init(string:)) }
    }

    struct Album: Identifiable, Hashable {
        let id: Int
        let title: String
        let year: Int?
        let cover: URL?
        let isCompilation: Bool
        /// Alle Titel des Albums in Reihenfolge.
        let tracks: [String]
        /// Welche der Hits (Index in `Result.hits`) auf dem Album vorkommen.
        let matched: [Int]
        /// Enthält den gesuchten Titel (nur bei der Suche nach einem Song).
        var hasFocus = false

        /// Live-Mitschnitte erkennt man am Titel; sie lassen sich in der Ansicht ausblenden.
        var isLive: Bool {
            let t = title.lowercased()
            return ["live", "in concert", "unplugged", "konzert", "on tour", "world tour"].contains { t.contains($0) }
        }
        /// Anteil der Albumtitel, die Hits sind: hoch bei kompakten Best-ofs.
        var quota: Double { tracks.isEmpty ? 0 : Double(matched.count) / Double(tracks.count) }
    }

    /// Treffer der Titelsuche.
    struct Song: Identifiable, Hashable {
        let id: Int
        let title: String
        let artist: Artist
    }

    struct Result {
        let artist: Artist
        /// Gesuchter Titel, falls nach einem Song gesucht wurde.
        var focus: String? = nil
        let hits: [String]
        let albums: [Album]
    }

    // MARK: Abfragen

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private struct Page<T: Decodable>: Decodable { let data: [T]?; let next: String? }

    private static func get<T: Decodable>(_ type: T.Type, _ url: URL) async -> T? {
        for attempt in 0..<2 {
            if let (data, resp) = try? await session.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
               let v = try? JSONDecoder().decode(T.self, from: data) { return v }
            if attempt == 0 { try? await Task.sleep(for: .milliseconds(600)) }
        }
        return nil
    }

    private static func url(_ path: String, _ query: [String: String] = [:]) -> URL? {
        var c = URLComponents(string: "https://api.deezer.com/" + path)
        c?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c?.url
    }

    static func searchArtists(_ query: String) async -> [Artist] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let u = url("search/artist", ["q": q, "limit": "5"]) else { return [] }
        return await get(Page<Artist>.self, u)?.data ?? []
    }

    private struct SongDTO: Decodable {
        struct A: Decodable { let id: Int; let name: String; let picture_medium: String? }
        let id: Int; let title: String?; let title_short: String?; let artist: A?
    }

    /// Titelsuche (verträgt kleine Tippfehler). Gleiche Titel desselben Künstlers werden zusammengefasst.
    static func searchSongs(_ query: String) async -> [Song] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let u = url("search/track", ["q": q, "limit": "20"]) else { return [] }
        var seen = Set<String>(), out: [Song] = []
        for d in await get(Page<SongDTO>.self, u)?.data ?? [] {
            guard let a = d.artist, let t = d.title_short ?? d.title, !t.isEmpty else { continue }
            let key = "\(a.id)|\(normalize(t))"
            guard seen.insert(key).inserted else { continue }
            out.append(Song(id: d.id, title: t, artist: Artist(id: a.id, name: a.name, picture_medium: a.picture_medium)))
            if out.count >= 5 { break }
        }
        return out
    }

    private struct TopTrack: Decodable { let title: String?; let title_short: String? }
    private struct AlbumInfo: Decodable {
        let id: Int
        let title: String
        let record_type: String?
        let release_date: String?
        let cover_big: String?
    }
    private struct TrackInfo: Decodable { let title: String?; let title_short: String? }

    // MARK: Auswertung

    /// Holt die bekanntesten Titel und prüft die Alben des Künstlers. `progress` meldet (erledigt, gesamt).
    static func analyse(_ artist: Artist, focus: String? = nil, hitCount: Int = 30, progress: @escaping @Sendable (Int, Int) -> Void) async -> Result? {
        guard let topURL = url("artist/\(artist.id)/top", ["limit": String(max(10, min(hitCount, 50)))]),
              let top = await get(Page<TopTrack>.self, topURL)?.data, !top.isEmpty else { return nil }

        // Doppelte Hits (z. B. Live-Fassung desselben Titels) fallen weg.
        var hits: [String] = [], seen = Set<String>()
        for t in top {
            let name = t.title_short ?? t.title ?? ""
            let key = normalize(name)
            if !key.isEmpty, seen.insert(key).inserted { hits.append(name) }
        }
        let hitKeys = hits.map(normalize)
        let focusKey = focus.map(normalize) ?? ""

        var infos: [AlbumInfo] = []
        var next = url("artist/\(artist.id)/albums", ["limit": "100"])
        var pages = 0
        while let u = next, pages < 3, let page = await get(Page<AlbumInfo>.self, u) {
            infos += page.data ?? []
            next = page.next.flatMap(URL.init(string:)); pages += 1
        }
        let candidates = dedupe(infos.filter { ["album", "compile"].contains($0.record_type ?? "album") }).prefix(70)
        let total = candidates.count
        progress(0, total)

        var albums: [Album] = []
        var done = 0
        let list = Array(candidates)
        for chunk in stride(from: 0, to: list.count, by: 6).map({ Array(list[$0..<min($0 + 6, list.count)]) }) {
            await withTaskGroup(of: Album?.self) { group in
                for info in chunk {
                    group.addTask {
                        guard let u = url("album/\(info.id)/tracks", ["limit": "100"]),
                              let tracks = await get(Page<TrackInfo>.self, u)?.data, !tracks.isEmpty else { return nil }
                        let names = tracks.map { $0.title_short ?? $0.title ?? "" }
                        let keys = Set(names.map(normalize))
                        let matched = hitKeys.enumerated().filter { keys.contains($0.element) }.map(\.offset)
                        return Album(id: info.id, title: info.title, year: info.release_date.flatMap { Int($0.prefix(4)) },
                                     cover: info.cover_big.flatMap(URL.init(string:)), isCompilation: info.record_type == "compile",
                                     tracks: names, matched: matched, hasFocus: !focusKey.isEmpty && keys.contains(focusKey))
                    }
                }
                for await a in group {
                    done += 1; progress(done, total)
                    if let a, !a.matched.isEmpty || a.hasFocus { albums.append(a) }
                }
            }
        }
        albums.sort {
            if $0.hasFocus != $1.hasFocus { return $0.hasFocus }
            if $0.matched.count != $1.matched.count { return $0.matched.count > $1.matched.count }
            if $0.tracks.count != $1.tracks.count { return $0.tracks.count < $1.tracks.count }   // kompakter zuerst
            return ($0.year ?? 9999) < ($1.year ?? 9999)
        }
        return Result(artist: artist, focus: focus, hits: hits, albums: Array(albums.prefix(40)))
    }

    // MARK: Hilfen

    /// Pro Albumtitel nur eine Ausgabe: bevorzugt die ohne „Deluxe“, „Remastered“ usw.
    private static func dedupe(_ infos: [AlbumInfo]) -> [AlbumInfo] {
        var best: [String: AlbumInfo] = [:], order: [String] = []
        for i in infos {
            let key = normalize(i.title)
            guard !key.isEmpty else { continue }
            if let cur = best[key] { if i.title.count < cur.title.count { best[key] = i } }
            else { best[key] = i; order.append(key) }
        }
        return order.compactMap { best[$0] }
    }

    /// Vergleichsschreibweise eines Titels: ohne Klammerzusätze, „– Remastered“, „feat. …“, Akzente und Sonderzeichen.
    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
        if let r = t.range(of: " - ") { t = String(t[..<r.lowerBound]) }                       // „Titel - 2011 Remaster“
        if let r = t.range(of: " – ") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: #"[\(\[][^\)\]]*[\)\]]"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\b(feat|ft|featuring)\b.*$"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\b(deluxe|remastered|remaster|edition|expanded|anniversary|version|mono|stereo)\b"#, with: " ", options: .regularExpression)
        t = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return t.filter { $0.isLetter || $0.isNumber }
    }

    /// Discogs-Suche nach der Vinyl-Ausgabe im Browser.
    static func discogsURL(artist: String, album: String) -> URL? {
        var c = URLComponents(string: "https://www.discogs.com/search/")
        c?.queryItems = [.init(name: "q", value: "\(artist) \(album)"), .init(name: "type", value: "release"), .init(name: "format_exact", value: "Vinyl")]
        return c?.url
    }
}
