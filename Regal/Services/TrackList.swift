import Foundation

/// Titelliste einer LP oder CD. Gespeichert wird Text mit einer Zeile je Titel: „Position⇥Titel⇥Dauer“.
/// Zeilen ohne Tabulator zählen als reiner Titel, die Liste lässt sich also auch von Hand tippen.
enum TrackList {
    struct Track: Hashable {
        var position: String
        var title: String
        var duration: String
    }

    static func encode(_ tracks: [Track]) -> String {
        tracks.map { "\($0.position)\t\($0.title)\t\($0.duration)" }.joined(separator: "\n")
    }

    static func decode(_ text: String) -> [Track] {
        text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let p = line.split(separator: "\t", omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) }
            if p.count == 1 { return p[0].isEmpty ? nil : Track(position: "", title: p[0], duration: "") }
            return Track(position: p[0], title: p[1], duration: p.count > 2 ? p[2] : "")
        }
    }

    /// Pro Sitzung wird eine Titelliste je Artikel nur einmal selbsttätig gesucht.
    @MainActor private static var tried = Set<String>()
    @MainActor static func markTried(_ uid: String) -> Bool { tried.insert(uid).inserted }

    /// Neue LP oder CD: Titelliste im Hintergrund holen, sobald der Artikel angelegt ist.
    @MainActor static func fetchIfNeeded(_ item: Item) {
        guard item.kind == .lp || item.kind == .cd, item.tracklist.isEmpty, markTried(item.uid) else { return }
        let id = item.discogsID, code = item.barcode, title = item.title, creator = item.creator
        Task {
            if let t = await fetch(discogsID: id, barcode: code, title: title, creator: creator), item.tracklist.isEmpty { item.tracklist = t }
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "Regal/1.2 (private collection app)"]
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    /// Holt die Titelliste: zuerst von Discogs (wenn die Release-ID und der Zugang bekannt sind), sonst von MusicBrainz
    /// über den Strichcode oder Titel und Interpret.
    static func fetch(discogsID: Int?, barcode: String, title: String, creator: String) async -> String? {
        if let id = discogsID, let token = Keychain.get("discogsToken"), !token.isEmpty,
           let t = await discogs(id: id, token: token), !t.isEmpty { return encode(t) }
        if let t = await musicBrainz(barcode: barcode, title: title, creator: creator), !t.isEmpty { return encode(t) }
        return nil
    }

    private struct DiscogsRelease: Decodable {
        struct T: Decodable { let position: String?; let title: String?; let duration: String?; let type_: String? }
        let tracklist: [T]?
    }

    private static func discogs(id: Int, token: String) async -> [Track]? {
        guard let url = URL(string: "https://api.discogs.com/releases/\(id)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let r = try? JSONDecoder().decode(DiscogsRelease.self, from: data) else { return nil }
        return (r.tracklist ?? []).filter { ($0.type_ ?? "track") == "track" && !($0.title ?? "").isEmpty }
            .map { Track(position: $0.position ?? "", title: $0.title ?? "", duration: $0.duration ?? "") }
    }

    private struct MBSearch: Decodable { struct R: Decodable { let id: String }; let releases: [R]? }
    private struct MBRelease: Decodable {
        struct Media: Decodable {
            struct Tr: Decodable { let number: String?; let title: String?; let length: Int? }
            let tracks: [Tr]?
        }
        let media: [Media]?
    }

    private static func musicBrainz(barcode: String, title: String, creator: String) async -> [Track]? {
        let query = barcode.isEmpty ? "release:\"\(title)\" AND artist:\"\(creator)\"" : "barcode:\(barcode)"
        var c = URLComponents(string: "https://musicbrainz.org/ws/2/release/")
        c?.queryItems = [.init(name: "query", value: query), .init(name: "fmt", value: "json"), .init(name: "limit", value: "1")]
        await MusicBrainzGate.shared.wait()
        guard let url = c?.url, let (d1, r1) = try? await session.data(from: url), (r1 as? HTTPURLResponse)?.statusCode == 200,
              let id = (try? JSONDecoder().decode(MBSearch.self, from: d1))?.releases?.first?.id else { return nil }
        await MusicBrainzGate.shared.wait()                              // MusicBrainz erlaubt eine Anfrage pro Sekunde
        guard let u2 = URL(string: "https://musicbrainz.org/ws/2/release/\(id)?inc=recordings&fmt=json"),
              let (d2, r2) = try? await session.data(from: u2), (r2 as? HTTPURLResponse)?.statusCode == 200,
              let rel = try? JSONDecoder().decode(MBRelease.self, from: d2) else { return nil }
        return (rel.media ?? []).flatMap { $0.tracks ?? [] }.compactMap { t in
            guard let title = t.title, !title.isEmpty else { return nil }
            let secs = (t.length ?? 0) / 1000
            return Track(position: t.number ?? "", title: title, duration: secs > 0 ? String(format: "%d:%02d", secs / 60, secs % 60) : "")
        }
    }
}
