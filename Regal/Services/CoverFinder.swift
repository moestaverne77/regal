import AppKit
import Foundation

struct CoverCandidate: Identifiable {
    let id = UUID()
    let source: String
    let data: Data
    let size: CGSize
}

/// Sammelt Cover aus mehreren Quellen: Open Library, Google Books, Discogs, Cover Art Archive,
/// UPCitemdb, Deezer und iTunes. Amazon wird bewusst nicht abgefragt (keine freie Schnittstelle).
struct CoverFinder {
    private let lookup = LookupService()

    /// Alle brauchbaren Kandidaten (parallel geladen und geprüft) für die Auswahl.
    func candidates(barcode: String, query: String, kind: MediaKind) async -> [CoverCandidate] {
        let urls = Array(await sourceURLs(barcode: barcode, query: query, kind: kind).prefix(26))
        var results: [(Int, CoverCandidate)] = []
        await withTaskGroup(of: (Int, CoverCandidate?).self) { group in
            for (i, entry) in urls.enumerated() {
                group.addTask { (i, await self.download(entry.url, source: entry.source)) }
            }
            for await (i, c) in group { if let c { results.append((i, c)) } }
        }
        var seen = Set<Int>()
        return results.sorted { $0.0 < $1.0 }.map(\.1).filter { seen.insert($0.data.hashValue).inserted }
    }

    /// Das erste brauchbare Cover (für automatische Läufe).
    func best(barcode: String, query: String, kind: MediaKind) async -> Data? {
        // Wikipedia liefert gelegentlich Fremdbilder – nur für die manuelle Auswahl, nicht für den Automatiklauf.
        for entry in await sourceURLs(barcode: barcode, query: query, kind: kind).filter({ $0.source != "Wikipedia" }).prefix(14) {
            if let c = await download(entry.url, source: entry.source) { return c.data }
        }
        return nil
    }

    func sourceURLs(barcode: String, query: String, kind: MediaKind) async -> [(source: String, url: URL)] {
        var out: [(source: String, url: URL)] = []
        func add(_ source: String, _ url: URL?) {
            guard let url, !out.contains(where: { $0.url == url }) else { return }
            out.append((source, url))
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        let code = barcode.filter { $0.isNumber || $0 == "X" }

        if [10, 13].contains(code.count), kind == .book || code.count == 10 || code.hasPrefix("978") || code.hasPrefix("979") {
            add("Open Library", URL(string: "https://covers.openlibrary.org/b/isbn/\(code)-L.jpg?default=false"))
        }

        async let byCode: [ItemDraft] = code.isEmpty ? [] : lookup.search(code, kind: nil)
        async let byText: [ItemDraft] = q.isEmpty ? [] : lookup.search(q, kind: kind)
        async let deezer: [URL] = ((kind == .cd || kind == .lp) && !q.isEmpty) ? deezerCovers(q) : []
        async let itunes: [URL] = q.isEmpty ? [] : itunesCovers(q, kind)
        async let igdb: [URL] = (kind == .game && !q.isEmpty) ? WebCovers.igdb(q) : []
        async let google: [URL] = q.isEmpty ? [] : WebCovers.google(q, kind)
        async let wiki: [URL] = q.isEmpty ? [] : WebCovers.wikipedia(q, kind)

        for d in await byCode { add(d.source, d.coverURL); d.moreCovers.forEach { add(d.source, $0) } }
        for u in await igdb { add("IGDB", u) }
        for d in await byText { add(d.source, d.coverURL); d.moreCovers.forEach { add(d.source, $0) } }
        for u in await deezer { add("Deezer", u) }
        for u in await itunes { add("iTunes", u) }
        for u in await google { add("Google", u) }
        for u in await wiki { add("Wikipedia", u) }
        return out
    }

    func download(_ url: URL, source: String) async -> CoverCandidate? {
        guard let data = await lookup.coverData(from: url),
              let rep = NSImage(data: data)?.representations.first else { return nil }
        let size = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        guard min(size.width, size.height) >= 90 else { return nil }
        return CoverCandidate(source: source, data: data, size: size)
    }

    // MARK: Deezer (ohne Schlüssel)

    private struct DeezerResponse: Decodable {
        struct Album: Decodable { let cover_xl: String?; let cover_big: String? }
        let data: [Album]?
    }

    private func deezerCovers(_ q: String) async -> [URL] {
        guard let url = lookup.makeURL("https://api.deezer.com/search/album", ["q": q, "limit": "4"]),
              let r: DeezerResponse = await lookup.fetch(url) else { return [] }
        return (r.data ?? []).compactMap { ($0.cover_xl ?? $0.cover_big).flatMap(URL.init(string:)) }
    }

    // MARK: iTunes Search (ohne Schlüssel): Alben, Filme, E-Books

    private struct ITunesResponse: Decodable {
        struct R: Decodable { let artworkUrl100: String? }
        let results: [R]?
    }

    private func itunesCovers(_ q: String, _ kind: MediaKind) async -> [URL] {
        let entity: String
        switch kind {
        case .cd, .lp: entity = "album"
        case .dvd, .bluray: entity = "movie"
        case .book: entity = "ebook"
        default: return []
        }
        guard let url = lookup.makeURL("https://itunes.apple.com/search",
                                       ["term": q, "entity": entity, "limit": "4", "country": "de"]),
              let r: ITunesResponse = await lookup.fetch(url) else { return [] }
        return (r.results ?? []).compactMap {
            $0.artworkUrl100?.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")
        }.compactMap(URL.init(string:))
    }
}
