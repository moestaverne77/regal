import SwiftData
import SwiftUI

/// Hängt am Hauptfenster: zeigt empfangene Artikel und Meldungen rund ums Teilen und hält Freigaben aktuell.
struct SharingHost: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .sheet(item: Bindable(ShareInbox.shared).incoming) { SharedItemsSheet(incoming: $0) }
            .alert("Teilen", isPresented: Binding(get: { ShareInbox.shared.notice != nil },
                                                  set: { if !$0 { ShareInbox.shared.notice = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(ShareInbox.shared.notice ?? "") }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                // Erst die App in Ruhe starten lassen; ein eben gesynctes Regal ist dann auch schon da.
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                await FriendShare.shared.updateIfDue(in: context.container)
                await FriendStore.shared.refreshIfDue()
            }
    }
}

/// Cover eines fremden Artikels, außerhalb des Hauptthreads geladen.
struct SharedCover: View {
    let kind: MediaKind
    let key: String
    let load: @Sendable () -> Data?
    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                Image(platform: image).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 4).fill(.quaternary)
                    .aspectRatio(kind.coverAspect, contentMode: .fit)
                    .overlay { Image(systemName: kind.symbol).foregroundStyle(.secondary) }
            }
        }
        .task(id: key) {
            let load = load
            let data = await Task.detached { load() }.value
            image = data.flatMap { PlatformImage(data: $0) }
        }
        .accessibilityHidden(true)
    }
}

/// Vorschau empfangener Artikel. Nichts wird übernommen, bevor man sich entscheidet.
struct SharedItemsSheet: View {
    let incoming: IncomingItems
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var known: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(incoming.items.count) Artikel empfangen").font(.headline)
                Text("Wähle aus, was du übernehmen möchtest. Schon Vorhandenes ist abgewählt.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            List(incoming.items) { item in row(item) }
            Divider()
            buttons.padding()
        }
        #if os(macOS)
        .frame(width: 520, height: 520)
        #endif
        .onAppear(perform: check)
    }

    private func check() {
        let existing = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate<Item> { $0.trashedAt == nil }))) ?? []
        let matcher = SharedMatcher(existing)
        known = Set(incoming.items.filter { matcher.knows($0) }.map(\.uid))
        selected = Set(incoming.items.map(\.uid)).subtracting(known)
    }

    private func row(_ item: SharedItem) -> some View {
        let on = selected.contains(item.uid)
        let cover = item.cover
        return Button {
            if on { selected.remove(item.uid) } else { selected.insert(item.uid) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Color.accentColor : .secondary)
                SharedCover(kind: item.mediaKind, key: item.uid) { cover }
                    .frame(width: 40, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(2)
                    Text([item.creator ?? "", item.mediaKind.singular].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if known.contains(item.uid) {
                        Text("Schon vorhanden").font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var wishButton: some View {
        Button("Auf die Wunschliste") { take(wishlist: true) }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(selected.isEmpty)
    }
    private var shelfButton: some View {
        Button("In mein Regal") { take(wishlist: false) }.disabled(selected.isEmpty)
    }
    private var cancelButton: some View {
        Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack { cancelButton; Spacer(); shelfButton; wishButton }
            VStack(spacing: 14) { wishButton; shelfButton; cancelButton }.frame(maxWidth: .infinity)
        }
    }

    private func take(wishlist: Bool) {
        for shared in incoming.items where selected.contains(shared.uid) {
            let item = shared.makeItem(cover: shared.cover)
            item.isWishlist = wishlist
            context.insert(item)
        }
        try? context.save()
        dismiss()
    }
}

/// Ansicht „Freunde“: die eigene Freigabe und die Regale, die andere freigegeben haben.
struct FriendsView: View {
    /// Suchtext des Hauptfensters (Mac); auf iOS hat das Regal des Freundes ein eigenes Suchfeld.
    var search = ""
    @Environment(\.modelContext) private var context
    @Query(sort: \SmartShelf.createdAt) private var shelves: [SmartShelf]
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var items: [Item]
    @State private var draft = FriendScope()
    @State private var draftName = ""
    @State private var openID: String?
    @State private var confirmStop = false
    @State private var leaving: FriendLibrary?

    private var share: FriendShare { FriendShare.shared }
    private var store: FriendStore { FriendStore.shared }
    private var opened: FriendLibrary? { store.friends.first { $0.id == openID } }

    var body: some View {
        content
            .task {
                await store.loadCache()
                draft = share.scope
                await share.refresh()
                if draftName.isEmpty { draftName = share.publicName }
                await store.refresh()
            }
            .confirmationDialog("Freigabe beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Freigabe beenden", role: .destructive) { Task { await share.stop() } }
            } message: {
                Text("Deine Freunde sehen dein Regal dann nicht mehr. Deine eigene Sammlung bleibt unverändert.")
            }
            .confirmationDialog("Regal von \(leaving?.name ?? "") entfernen?",
                                isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
                                titleVisibility: .visible, presenting: leaving) { friend in
                Button("Entfernen", role: .destructive) { Task { await store.leave(friend) } }
            } message: { _ in
                Text("Um es wieder zu sehen, brauchst du den Einladungslink.")
            }
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        if let friend = opened {
            VStack(spacing: 0) {
                HStack {
                    Button("Freunde", systemImage: "chevron.left") { openID = nil }
                    Text(friend.name).font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
                FriendLibraryView(friend: friend, search: search)
            }
        } else {
            overview.formStyle(.grouped)
        }
        #else
        overview
            .navigationTitle("Freunde")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.refresh() }
            .navigationDestination(item: $openID) { id in
                if let friend = store.friends.first(where: { $0.id == id }) { FriendLibraryScreen(friend: friend) }
            }
        #endif
    }

    private var overview: some View {
        Form {
            friendsSection
            if share.share == nil { setupSection } else { shareSection }
            Section {
                ShareLink(item: AppStoreLink.url) { Label("Link zu Regal im App Store senden …", systemImage: "arrow.down.app") }
            } footer: {
                Text("Für Freunde, die Regal noch nicht haben. Ohne die App lassen sich gesendete Artikel und Einladungen nicht öffnen.")
            }
        }
    }

    // MARK: Regale von Freunden

    private var friendsSection: some View {
        Section {
            if store.friends.isEmpty {
                Text(store.busy ? String(localized: "Suche nach freigegebenen Regalen …")
                     : String(localized: "Noch hat niemand ein Regal für dich freigegeben. Öffne dazu den Einladungslink, den du bekommen hast."))
                    .foregroundStyle(.secondary)
            }
            ForEach(store.friends) { friend in
                Button { openID = friend.id } label: {
                    HStack {
                        Label(friend.name, systemImage: "person.crop.circle")
                        Spacer()
                        Text("\(friend.items.count) Artikel").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Entfernen …", role: .destructive) { leaving = friend } }
            }
            if let e = store.lastError { Text(e).font(.callout).foregroundStyle(.red) }
        } header: {
            HStack {
                Text("Regale von Freunden")
                Spacer()
                if store.busy { ProgressView().controlSize(.small) } else {
                    Button("Aktualisieren", systemImage: "arrow.clockwise") { Task { await store.refresh() } }
                        .labelStyle(.iconOnly)
                }
            }
        }
    }

    // MARK: Eigene Freigabe

    private var setupSection: some View {
        Section {
            nameField
            scopeControls
            Button("Freigabe einrichten") { Task { await share.start(draft, name: draftName, in: context.container) } }
                .disabled(share.busy || draft.isEmpty || cleanName.isEmpty)
            status
        } header: { Text("Mein Regal freigeben") } footer: {
            Text("Eingeladene Freunde können dein Regal in der App Regal ansehen, aber nichts ändern. Preise, Standort, Notizen, Tags und die Namen deiner Kontakte werden nicht geteilt.")
        }
    }

    private var shareSection: some View {
        Section {
            if share.publishesHere {
                Button("Personen einladen oder verwalten …", systemImage: "person.badge.plus") {
                    if let s = share.share { ShareInviter.shared.show(s) }
                }
                .disabled(share.busy)
                if !share.participantNames.isEmpty {
                    LabeledContent("Dabei sind", value: share.participantNames.joined(separator: ", "))
                }
                nameField
                if !cleanName.isEmpty, cleanName != share.publicName {
                    Button("Namen übernehmen") { Task { await share.rename(draftName) } }.disabled(share.busy)
                }
                scopeControls
                if draft != share.scope {
                    Button("Auswahl übernehmen") { Task { await share.change(draft, in: context.container) } }
                        .disabled(share.busy || draft.isEmpty)
                }
                Button("Jetzt aktualisieren", systemImage: "arrow.clockwise") { Task { await share.update(in: context.container) } }
                    .disabled(share.busy)
            } else {
                Text("Dein Regal ist freigegeben, aktuell gehalten wird es von einem anderen deiner Geräte.")
                    .foregroundStyle(.secondary)
                scopeControls
                Button("Auf diesem Gerät weiterführen") { Task { await share.start(draft, name: draftName, in: context.container) } }
                    .disabled(share.busy || draft.isEmpty)
            }
            Button("Freigabe beenden …", role: .destructive) { confirmStop = true }.disabled(share.busy)
            status
        } header: { Text("Mein Regal ist freigegeben") } footer: {
            Text("Änderungen überträgt Regal, wenn die App geöffnet ist. Preise, Standort, Notizen, Tags und die Namen deiner Kontakte werden nicht geteilt.")
        }
    }

    private var cleanName: String { FriendTitle.clean(draftName) }

    private var nameField: some View {
        LabeledContent("Dein Name") {
            TextField("Dein Name", text: $draftName, prompt: Text("Für Freunde sichtbar"))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private var scopeControls: some View {
        Picker("Umfang", selection: $draft.everything) {
            Text("Ganze Sammlung").tag(true)
            Text("Auswahl").tag(false)
        }
        if !draft.everything {
            let used = Set(items.filter(\.isOwned).map(\.kindRaw))
            ForEach(MediaKind.allCases.filter { used.contains($0.rawValue) || draft.kinds.contains($0.rawValue) }) { kind in
                Toggle(kind.title, isOn: member(\.kinds, kind.rawValue))
            }
            ForEach(shelves) { shelf in
                Toggle(shelf.name, isOn: member(\.shelves, shelf.uid))
            }
        }
    }

    private func member(_ key: WritableKeyPath<FriendScope, Set<String>>, _ id: String) -> Binding<Bool> {
        Binding(get: { draft[keyPath: key].contains(id) },
                set: { on in
                    if on { draft[keyPath: key].insert(id) } else { draft[keyPath: key].remove(id) }
                })
    }

    @ViewBuilder private var status: some View {
        if share.busy {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(share.progress ?? String(localized: "Einen Moment …")).foregroundStyle(.secondary)
            }
        } else if let e = share.lastError {
            Text(e).font(.callout).foregroundStyle(.red)
        } else if share.publishesHere, let t = share.lastSync {
            Text("Zuletzt übertragen: \(t.formatted(date: .abbreviated, time: .shortened))")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

#if os(iOS)
private struct FriendLibraryScreen: View {
    let friend: FriendLibrary
    @State private var search = ""
    var body: some View {
        FriendLibraryView(friend: friend, search: search)
            .searchable(text: $search, prompt: Text("Regal durchsuchen"))
            .navigationTitle(friend.name)
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif

/// Das Regal eines Freundes zum Stöbern.
struct FriendLibraryView: View {
    let friend: FriendLibrary
    var search = ""
    @State private var kind: String?
    @State private var detail: SharedItem?

    private var visible: [SharedItem] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return friend.items.filter { (kind == nil || $0.kind == kind) && (q.isEmpty || $0.matches(q)) }
    }
    private var kinds: [MediaKind] {
        let used = Set(friend.items.map(\.mediaKind))
        return MediaKind.allCases.filter { used.contains($0) }
    }

    var body: some View {
        let list = visible
        ScrollView {
            if kinds.count > 1 {
                Picker("Typ", selection: $kind) {
                    Text("Alle Typen").tag(String?.none)
                    ForEach(kinds) { Text($0.title).tag(String?.some($0.rawValue)) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .padding(.top, 10)
            }
            if list.isEmpty {
                ContentUnavailableView("Keine Treffer", systemImage: "books.vertical").padding(.top, 40)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 14)], spacing: 18) {
                ForEach(list) { item in
                    Button { detail = item } label: { cell(item) }.buttonStyle(.plain)
                }
            }
            .padding()
        }
        .sheet(item: $detail) { FriendItemSheet(item: $0, friend: friend) }
    }

    private func cell(_ item: SharedItem) -> some View {
        VStack(spacing: 4) {
            FriendCover(item: item, friend: friend).frame(height: 150, alignment: .bottom)
            Text(item.title).font(.caption).lineLimit(2).multilineTextAlignment(.center)
            if let c = item.creator { Text(c).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            if item.lent == true { Text("Gerade verliehen").font(.caption2).foregroundStyle(.orange) }
        }
        .contentShape(Rectangle())
    }
}

private struct FriendCover: View {
    let item: SharedItem
    let friend: FriendLibrary
    var body: some View {
        let file = friend.coverFile(item.uid)
        SharedCover(kind: item.mediaKind, key: "\(item.uid)-\(friend.updatedAt.timeIntervalSince1970)") { try? Data(contentsOf: file) }
    }
}

/// Einzelner Artikel eines Freundes: ansehen, Ausleihe anfragen, auf die eigene Wunschliste.
struct FriendItemSheet: View {
    let item: SharedItem
    let friend: FriendLibrary
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var added = false
    @State private var known = false

    private var request: String {
        let what = [item.title, item.creator ?? ""].filter { !$0.isEmpty }.joined(separator: " – ")
        return String(localized: "Hallo, ich habe „\(what)“ in deinem Regal gesehen. Darf ich mir das ausleihen?")
    }
    private var meta: String {
        [item.mediaKind.singular, item.publisher ?? "", item.year.map(String.init) ?? "", item.genre ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private var tracks: [String] {
        (item.tracklist ?? "").split(separator: "\n").map { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            return String(f.count > 1 ? f[1] : f[0])
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    FriendCover(item: item, friend: friend).frame(maxWidth: .infinity).frame(height: 240)
                    Text(item.title).font(.title2.bold())
                    if let c = item.creator { Text(c).font(.headline).foregroundStyle(.secondary) }
                    Text(meta).font(.callout).foregroundStyle(.secondary)
                    if item.lent == true {
                        Label("Gerade verliehen", systemImage: "person.crop.circle.badge.clock").foregroundStyle(.orange)
                    }
                    if let s = item.summary { Text(s).font(.callout) }
                    if !tracks.isEmpty {
                        Text("Titelliste").font(.headline)
                        ForEach(Array(tracks.enumerated()), id: \.offset) { Text($0.element).font(.callout) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack { closeButton; Spacer(); wishButton; askButton }
                VStack(spacing: 14) { askButton; wishButton; closeButton }.frame(maxWidth: .infinity)
            }
            .padding()
        }
        #if os(macOS)
        .frame(width: 520, height: 620)
        #endif
        .onAppear {
            let existing = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate<Item> { $0.trashedAt == nil }))) ?? []
            known = SharedMatcher(existing).knows(item)
        }
    }

    private var askButton: some View {
        ShareLink(item: request) { Label("Ausleihen anfragen", systemImage: "paperplane") }
            .buttonStyle(.borderedProminent)
    }
    private var wishButton: some View {
        Button(added ? String(localized: "Auf der Wunschliste") : known ? String(localized: "Schon vorhanden") : String(localized: "Auf meine Wunschliste"),
               systemImage: added || known ? "checkmark" : "heart") {
            let new = item.makeItem(cover: try? Data(contentsOf: friend.coverFile(item.uid)))
            new.isWishlist = true
            context.insert(new)
            try? context.save()
            added = true
        }
        .disabled(added || known)
    }
    private var closeButton: some View {
        Button("Schließen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
    }
}
