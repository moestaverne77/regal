import SwiftData
import SwiftUI

/// Vorschläge aus deinen Lieblingsautoren, -interpreten und -genres – ohne etwas zu doppeln.
struct RecommendationsView: View {
    struct Rec: Identifiable { let id = UUID(); let draft: ItemDraft; let reason: String }

    @Environment(\.modelContext) private var context
    let items: [Item]
    @State private var recs: [Rec] = []
    @State private var loading = false
    @State private var added = Set<UUID>()
    @State private var showHits = false
    private let lookup = LookupService()

    var body: some View {
        Group {
            if loading && recs.isEmpty {
                ProgressView("Suche passende Titel …")
            } else if recs.isEmpty {
                ContentUnavailableView("Noch keine Vorschläge", systemImage: "sparkles",
                                       description: Text("Mit ein paar Büchern, LPs oder CDs im Regal gibt es hier Empfehlungen."))
            } else {
                List(recs) { rec in
                    HStack(spacing: 12) {
                        AsyncImage(url: rec.draft.coverURL.map(Self.secure)) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Rectangle().fill(.quaternary)
                        }
                        .frame(width: 44, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rec.draft.title).lineLimit(2)
                            Text([rec.draft.creator, rec.draft.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                            Text(rec.reason).font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        if added.contains(rec.id) {
                            Label("Gemerkt", systemImage: "checkmark").foregroundStyle(.secondary)
                        } else {
                            Button("Auf die Wunschliste", systemImage: "heart") { wish(rec) }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .toolbar {
            ToolbarItem { Button("Hit-Finder", systemImage: "music.note.list") { showHits = true }.labelStyle(.titleAndIcon) }
            ToolbarItem { Button("Neu laden", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(loading) }
        }
        .task { if recs.isEmpty { await load() } }
        .sheet(isPresented: $showHits) { HitFinderView(items: items) }
    }

    private static func secure(_ url: URL) -> URL {
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if c?.scheme == "http" { c?.scheme = "https" }
        return c?.url ?? url
    }

    private func key(_ title: String, _ creator: String) -> String { (title + "|" + creator).lowercased() }

    private func load() async {
        loading = true
        defer { loading = false }
        let owned = items.filter(\.isOwned)
        var known = Set(items.map { key($0.title, $0.creator) })
        let knownCodes = Set(items.map(\.barcode).filter { !$0.isEmpty })

        func score(_ i: Item) -> Int { 1 + (i.rating >= 4 ? 3 : 0) }
        var creatorScore: [String: (Int, MediaKind)] = [:]
        for i in owned where !i.creator.isEmpty {
            let old = creatorScore[i.creator]?.0 ?? 0
            creatorScore[i.creator] = (old + score(i), i.kind)
        }
        let topCreators = creatorScore.sorted { $0.value.0 > $1.value.0 }.prefix(5)

        var genreScore: [String: Int] = [:]
        for i in owned where i.kind == .book && !i.primaryGenre.isEmpty { genreScore[i.primaryGenre, default: 0] += score(i) }
        let topGenres = genreScore.sorted { $0.value > $1.value }.prefix(2)

        var result: [Rec] = []
        func take(_ drafts: [ItemDraft], reason: String) {
            for d in drafts.prefix(8) where !d.title.isEmpty {
                let k = key(d.title, d.creator)
                if known.contains(k) || (!d.barcode.isEmpty && knownCodes.contains(d.barcode)) { continue }
                known.insert(k)
                result.append(Rec(draft: d, reason: reason))
                if result.filter({ $0.reason == reason }).count >= 4 { break }
            }
        }
        for (creator, info) in topCreators {
            let drafts = info.1 == .book ? await lookup.booksBy(author: creator)
                : (info.1 == .lp || info.1 == .cd) ? await lookup.releasesBy(artist: creator) : []
            take(drafts, reason: String(localized: "Weil du \(creator) im Regal hast"))
        }
        for (genre, _) in topGenres {
            take(await lookup.booksIn(subject: genre), reason: String(localized: "Passend zu deinem Genre „\(genre)“"))
        }
        recs = result.shuffled()
    }

    private func wish(_ rec: Rec) {
        let item = Item.make(from: rec.draft, kind: rec.draft.kind, cover: nil)
        item.isWishlist = true
        context.insert(item)
        added.insert(rec.id)
        Task {
            if let url = rec.draft.coverURL, let data = await lookup.coverData(from: url) { item.coverData = data }
        }
    }
}
