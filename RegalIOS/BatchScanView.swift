import SwiftData
import SwiftUI
import UIKit

/// Mehrere Strichcodes hintereinander scannen: Jeder Treffer landet automatisch im Regal.
struct BatchScanView: View {
    struct Entry: Identifiable {
        let id = UUID()
        let code: String
        var title: String
        var state: State
        enum State { case searching, added, duplicate, notFound }
    }

    var wishlist = false
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @State private var entries: [Entry] = []
    @State private var seen = Set<String>()
    @State private var asWishlist = false

    private var addedCount: Int { entries.filter { $0.state == .added }.count }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                BarcodeScannerView(continuous: true) { code in handle(code) }
                    .ignoresSafeArea()
                VStack(spacing: 8) {
                    Text("Halte nacheinander die Strichcodes vor die Kamera")
                        .font(.footnote.weight(.medium)).padding(8).background(.regularMaterial, in: Capsule())
                    if !entries.isEmpty {
                        List(entries) { e in
                            HStack {
                                icon(e.state)
                                VStack(alignment: .leading) {
                                    Text(e.title).lineLimit(1)
                                    Text(statusText(e)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .listStyle(.plain)
                        .frame(maxHeight: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal)
                    }
                }
                .padding(.bottom, 16)
            }
            .navigationTitle(String(localized: "\(addedCount) hinzugefügt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) {
                    Toggle(isOn: $asWishlist) { Image(systemName: "heart") }.toggleStyle(.button)
                }
            }
            .onAppear { asWishlist = wishlist }
        }
    }

    @ViewBuilder private func icon(_ s: Entry.State) -> some View {
        switch s {
        case .searching: ProgressView()
        case .added: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .duplicate: Image(systemName: "equal.circle.fill").foregroundStyle(.orange)
        case .notFound: Image(systemName: "questionmark.circle.fill").foregroundStyle(.red)
        }
    }

    private func statusText(_ e: Entry) -> String {
        switch e.state {
        case .searching: String(localized: "Suche …")
        case .added: asWishlist ? String(localized: "Auf die Wunschliste gesetzt") : String(localized: "Zum Regal hinzugefügt")
        case .duplicate: String(localized: "Schon im Regal")
        case .notFound: String(localized: "Nichts gefunden: \(e.code)")
        }
    }

    private func handle(_ code: String) {
        guard seen.insert(code).inserted else { return }
        let entry = Entry(code: code, title: code, state: .searching)
        entries.insert(entry, at: 0)
        if items.contains(where: { $0.barcode == code }) {
            update(entry.id) { $0.state = .duplicate }
            return
        }
        Task {
            let found = await LookupService().search(code, kind: nil)
            guard let draft = found.first else { update(entry.id) { $0.state = .notFound }; return }
            var cover: Data?
            if let url = draft.coverURL { cover = await LookupService().coverData(from: url) }
            let item = Item.make(from: draft, kind: draft.kind, cover: cover)
            item.isWishlist = asWishlist
            context.insert(item)
            EasterEggs.added(item)
            IOSDonation.shared.registerScan()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            update(entry.id) { $0.title = draft.title; $0.state = .added }
        }
    }

    private func update(_ id: UUID, _ change: (inout Entry) -> Void) {
        if let i = entries.firstIndex(where: { $0.id == id }) { change(&entries[i]) }
    }
}
