import AppKit
import SwiftData
import SwiftUI

struct RatingView: View {
    @Binding var rating: Int
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                Button { rating = (rating == i ? 0 : i) } label: {
                    Image(systemName: i <= rating ? "star.fill" : "star")
                }
                .buttonStyle(.plain)
                .foregroundStyle(i <= rating ? Color.yellow : Color.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bewertung")
        .accessibilityValue("\(rating) von 5 Sternen")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rating = min(5, rating + 1)
            case .decrement: rating = max(0, rating - 1)
            @unknown default: break
            }
        }
    }
}

struct ItemInspector: View {
    @Bindable var item: Item
    @AppStorage("detail3D") private var show3D = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onLend: () -> Void
    var onFindCover: () -> Void
    var onPhotoCover: () -> Void = {}
    @Query(filter: #Predicate<Item> { $0.trashedAt == nil }) private var allItems: [Item]
    @State private var seriesMessage: String?
    @State private var isRefreshing = false
    @State private var valueError: String?
    @State private var dropError: String?
    @State private var showCrop = false
    @State private var loadingTracks = false
    @State private var tracksMessage: String?

    var body: some View {
        form
            .coverDrop(onCover: { item.coverData = $0; dropError = nil }, onFail: { dropError = $0 })
            .sheet(isPresented: $showCrop) { CoverCropSheet(item: item) }
    }

    @State private var checkingPrice = false
    @State private var priceMessage: String?

    private var wishlistSection: some View {
        Section("Wunschliste") {
            TextField("Fundstelle (Link)", text: $item.sourceURL, prompt: Text("https://…"))
            TextField("Zielpreis", value: $item.wishPrice, format: .currency(code: "EUR"))
            if let found = item.foundPrice {
                LabeledContent("Preis auf der Seite") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(found.formatted(.currency(code: "EUR")))
                            .foregroundStyle(item.wishPrice.map { found <= $0 } == true ? Color.green : Color.primary)
                        if let at = item.foundPriceAt { Text(at.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary) }
                    }
                }
                if let target = item.wishPrice, found <= target {
                    Label("Zielpreis erreicht", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            if let priceMessage { Text(priceMessage).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button(checkingPrice ? String(localized: "Prüfe …") : String(localized: "Preis prüfen"), systemImage: "arrow.clockwise") {
                    Task { checkingPrice = true; priceMessage = await WishPrice.check(item); checkingPrice = false }
                }
                .disabled(checkingPrice || URL(string: item.sourceURL)?.host == nil)
                Button("Seite öffnen", systemImage: "safari") {
                    if let u = URL(string: item.sourceURL) { WebPreview.shared.open(u, title: item.title, item: item) }
                }
                .disabled(URL(string: item.sourceURL)?.host == nil)
            }
        }
    }

    private var seriesSection: some View {
        Section("Reihe") {
            TextField("Reihe", text: $item.series, prompt: Text("z. B. Scheibenwelt"))
            TextField("Band", value: $item.seriesNumber, format: .number, prompt: Text("z. B. 3"))
            HStack {
                let names = SeriesInfo.names(in: allItems)
                if !names.isEmpty {
                    Menu("Vorhandene Reihe …", systemImage: "list.bullet") {
                        ForEach(names, id: \.self) { name in Button(name) { item.series = name } }
                    }
                }
                Button("Aus Titel erkennen", systemImage: "wand.and.stars") {
                    if let found = SeriesInfo.parse(title: item.title) {
                        item.series = found.series
                        item.seriesNumber = found.number
                        seriesMessage = nil
                    } else {
                        seriesMessage = String(localized: "Im Titel steht kein „Band 3“, „Teil 2“ oder „#4“.")
                    }
                }
            }
            if let seriesMessage { Text(seriesMessage).font(.caption).foregroundStyle(.secondary) }
            if !item.series.isEmpty {
                let info = SeriesInfo.summary(of: item.series, in: allItems)
                if !info.owned.isEmpty {
                    LabeledContent("Vorhanden", value: SeriesInfo.ranges(info.owned))
                }
                if !info.wished.isEmpty {
                    LabeledContent("Auf der Wunschliste", value: SeriesInfo.ranges(info.wished))
                }
                if !info.missing.isEmpty {
                    LabeledContent("Es fehlen") {
                        Text(SeriesInfo.ranges(info.missing)).foregroundStyle(.orange)
                    }
                    Button("Fehlende Bände auf die Wunschliste", systemImage: "heart") { addMissing(info.missing) }
                } else if info.highest > 0 {
                    Label("Die Reihe ist bis Band \(info.highest) vollständig.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.callout)
                }
            }
        }
    }

    private func addMissing(_ numbers: [Int]) {
        guard let context = item.modelContext else { return }
        for n in numbers {
            let wish = Item(title: String(localized: "\(item.series) – Band \(n)"), kind: item.kind)
            wish.creator = item.creator
            wish.publisher = item.publisher
            wish.series = item.series
            wish.seriesNumber = Double(n)
            wish.isWishlist = true
            context.insert(wish)
        }
    }

    // MARK: Änderungen (widerrufbar)

    private var kindBinding: Binding<MediaKind> {
        Binding(get: { item.kind }, set: { setKind($0) })
    }
    private var statusBinding: Binding<ReadStatus> {
        Binding(get: { item.status }, set: { setStatus($0) })
    }
    private func setKind(_ kind: MediaKind) {
        ItemUndo.shared.change(String(localized: "Typ ändern"), [item]) { item.kind = kind }
    }
    private func setStatus(_ status: ReadStatus) {
        ItemUndo.shared.change(String(localized: "Status ändern"), [item]) { item.apply(status: status) }
    }
    private func keepWish() {
        ItemUndo.shared.change(String(localized: "In Besitz übernehmen"), [item]) { item.isWishlist = false }
    }
    private func keepBorrowed() {
        ItemUndo.shared.change(String(localized: "In Besitz übernehmen"), [item]) { item.isBorrowed = false }
    }
    private func trash() {
        ItemUndo.shared.change(String(localized: "In den Papierkorb legen"), [item]) { item.moveToTrash() }
    }
    private func markReturned(_ loan: Loan) {
        ItemUndo.shared.markReturned(loan)
    }

    @ViewBuilder private var loanSection: some View {
        Section("Verleih") {
            if let loan = item.activeLoan {
                LabeledContent("Verliehen an", value: loan.contactName)
                LabeledContent("Seit", value: loan.lentAt.formatted(date: .abbreviated, time: .omitted))
                if let due = loan.dueAt {
                    LabeledContent("Zurück bis") {
                        Text(due.formatted(date: .abbreviated, time: .omitted))
                            .foregroundStyle(loan.isOverdue ? Color.red : Color.primary)
                    }
                }
                ShareLink("Erinnerung senden …", item: loan.reminderText, subject: Text("Rückgabe"))
                Button("Zurückgegeben", systemImage: "arrow.uturn.backward") { markReturned(loan) }
            } else {
                Button("Verleihen …", systemImage: "person.crop.circle.badge.plus", action: onLend)
            }
            ForEach(item.pastLoans, id: \.uid) { loan in
                LabeledContent(loan.contactName) {
                    Text("\(loan.lentAt.formatted(date: .numeric, time: .omitted)) – \(loan.returnedAt?.formatted(date: .numeric, time: .omitted) ?? "")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var form: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    if show3D, item.coverData != nil {
                        MiniBookView(kind: item.kind, cover: item.coverData, title: item.title, creator: item.creator,
                                     pages: item.pageCount, animated: !reduceMotion)
                            .id("\(item.uid)-\(item.coverData?.count ?? 0)-\(item.title.hashValue)")
                            .frame(width: 200, height: 230)
                            .contextMenu { Button("3D-Ansicht ausschalten") { show3D = false } }
                            .help("Ziehen zum Drehen. Rechtsklick zum Ausschalten.")
                    } else {
                        CoverView(item: item).frame(maxWidth: 160, maxHeight: 220)
                            .contextMenu { if !show3D { Button("3D-Ansicht einschalten") { show3D = true } } }
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
                if let dropError { Text(dropError).font(.caption).foregroundStyle(.red) }
                Text("Eigenes Bild einfach hierher ziehen.").font(.caption).foregroundStyle(.secondary)
                Button(item.coverData == nil ? String(localized: "Cover suchen …") : String(localized: "Anderes Cover suchen …"), systemImage: "photo.badge.magnifyingglass", action: onFindCover)
                Button("Cover fotografieren …", systemImage: "camera", action: onPhotoCover)
                if let data = item.coverData {
                    Button("Zuschneiden …", systemImage: "crop") { showCrop = true }
                    HStack {
                        Button("Links drehen", systemImage: "rotate.left") {
                            if let d = CoverImage.rotate(data, turns: -1) { item.coverData = d }
                        }
                        Button("Rechts drehen", systemImage: "rotate.right") {
                            if let d = CoverImage.rotate(data, turns: 1) { item.coverData = d }
                        }
                    }
                }
                if item.isWishlist {
                    Button("In Besitz übernehmen", systemImage: "checkmark.circle") { keepWish() }
                }
            }

            if item.isWishlist { wishlistSection }

            Section("Details") {
                TextField("Titel", text: $item.title, axis: .vertical)
                TextField(item.kind == .book ? String(localized: "Autor") : String(localized: "Interpret / Regie"), text: $item.creator)
                Picker("Typ", selection: kindBinding) {
                    ForEach(MediaKind.allCases) { Text($0.singular).tag($0) }
                }
                TextField("Genre", text: $item.genre)
                TextField("Verlag / Label", text: $item.publisher)
                Picker("Sprache", selection: $item.language) {
                    Text("Keine Angabe").tag("")
                    if !item.language.isEmpty, !Languages.all.contains(where: { $0.code == item.language }) { Text(item.language).tag(item.language) }
                    Section { ForEach(Languages.frequent) { Text($0.name).tag($0.code) } }
                    Section { ForEach(Languages.all) { Text($0.name).tag($0.code) } }
                }
                TextField("Jahr", value: $item.year, format: .number.grouping(.never))
                if item.kind == .book { TextField("Seiten", value: $item.pageCount, format: .number) }
                TextField("EAN / ISBN", text: $item.barcode)
                    .onSubmit { item.barcode = Item.normalizedBarcode(item.barcode) }
                if item.kind == .lp || item.kind == .cd {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Titelliste")
                            Spacer()
                            if loadingTracks { ProgressView().controlSize(.small) }
                            Button("Laden", systemImage: "arrow.down.circle") { loadTracks() }
                                .disabled(loadingTracks)
                        }
                        TextEditor(text: $item.tracklist)
                            .font(.callout.monospaced())
                            .frame(minHeight: 80, maxHeight: 160)
                            .scrollContentBackground(.hidden)
                        if let tracksMessage { Text(tracksMessage).font(.caption).foregroundStyle(.secondary) }
                        else { Text("Eine Zeile je Titel. Die Liste erscheint in der großen Ansicht auf der Rückseite.").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if item.kind == .boardgame {
                    Text("Daten von [BoardGameGeek](https://boardgamegeek.com)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            seriesSection

            if !item.summary.isEmpty {
                Section("Beschreibung") {
                    Text(item.summary).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }

            Section("Besitz") {
                Picker("Zustand", selection: Binding(get: { item.condition }, set: { item.condition = $0 })) {
                    ForEach(Condition.allCases) { Text($0.label).tag($0) }
                }
                TextField("Standort", text: $item.location, prompt: Text("z. B. Wohnzimmer, Regal 2"))
                TextField("Tags", text: $item.tagsRaw, prompt: Text("Komma getrennt"))
                TextField("Kaufpreis", value: $item.purchasePrice, format: .currency(code: "EUR"))
                Toggle("Kaufdatum angeben", isOn: Binding(get: { item.purchaseDate != nil },
                                                          set: { item.purchaseDate = $0 ? .now : nil }))
                if item.purchaseDate != nil {
                    DatePicker("Gekauft am", selection: Binding(get: { item.purchaseDate ?? .now },
                                                                set: { item.purchaseDate = $0 }),
                               displayedComponents: .date)
                }
            }

            if item.isOwned {
                Section(item.kind == .book ? String(localized: "Lesen") : String(localized: "Nutzung")) {
                    Picker("Status", selection: statusBinding) {
                        ForEach(ReadStatus.allCases) { Text($0.label(for: item.kind)).tag($0) }
                    }
                    if item.startedAt != nil {
                        DatePicker("Begonnen am", selection: Binding(get: { item.startedAt ?? .now }, set: { item.startedAt = $0 }),
                                   displayedComponents: .date)
                    }
                    if item.finishedAt != nil {
                        DatePicker("Beendet am", selection: Binding(get: { item.finishedAt ?? .now }, set: { item.finishedAt = $0 }),
                                   displayedComponents: .date)
                    }
                    LabeledContent("Bewertung") { RatingView(rating: $item.rating) }
                    TextField("Kurzkritik", text: $item.review, prompt: Text("Was fandest du?"), axis: .vertical)
                        .lineLimit(2...6)
                }
            }

            Section("Wert") {
                if let median = item.valueMedian, let low = item.valueLow, let high = item.valueHigh {
                    LabeledContent("Schätzung", value: median.formatted(.currency(code: "EUR")))
                    if high - low > 0.005 {
                        LabeledContent("Spanne") {
                            Text("\(low.formatted(.currency(code: "EUR"))) – \(high.formatted(.currency(code: "EUR")))")
                        }
                    }
                    if let paid = item.purchasePrice {
                        let diff = median - paid
                        LabeledContent("Gegenüber Kauf") {
                            Text(diff.formatted(.currency(code: "EUR").sign(strategy: .always())))
                                .foregroundStyle(diff >= 0 ? Color.green : Color.red)
                        }
                    }
                    if item.hasManualValue {
                        Text("Eigener Wert").font(.caption).foregroundStyle(.secondary)
                    } else if let date = item.valueUpdatedAt {
                        Text("\(item.valueSource) · \(item.valueCount ?? 0) Treffer · \(date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Noch kein Wert ermittelt").foregroundStyle(.secondary)
                }
                TextField("Eigener Wert", value: Binding(get: { item.manualValue }, set: { item.manualValue = $0 }),
                          format: .currency(code: "EUR"), prompt: Text("z. B. 12,50 €"))
                if item.hasManualValue {
                    Text("Der eigene Wert wird beim Aktualisieren nicht überschrieben. Entferne ihn, um wieder die Schätzung zu nutzen.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Eigenen Wert entfernen", systemImage: "xmark.circle") { item.manualValue = nil }
                }
                if let valueError { Text(valueError).font(.caption).foregroundStyle(.red) }
                Button(isRefreshing ? String(localized: "Wird ermittelt …") : String(localized: "Wert aktualisieren"), systemImage: "arrow.clockwise") {
                    Task {
                        isRefreshing = true
                        valueError = await item.refreshValue()
                        isRefreshing = false
                    }
                }
                .disabled(isRefreshing || item.hasManualValue)
            }

            if item.isBorrowed {
                Section("Ausgeliehen") {
                    TextField("Von", text: $item.borrowedFrom)
                    DatePicker("Seit", selection: Binding(get: { item.borrowedAt ?? .now }, set: { item.borrowedAt = $0 }),
                               displayedComponents: .date)
                    Toggle("Rückgabe bis", isOn: Binding(get: { item.borrowedDue != nil },
                                                         set: { item.borrowedDue = $0 ? Calendar.current.date(byAdding: .day, value: 28, to: .now) : nil }))
                    if item.borrowedDue != nil {
                        DatePicker("Zurück bis", selection: Binding(get: { item.borrowedDue ?? .now }, set: { item.borrowedDue = $0 }),
                                   displayedComponents: .date)
                    }
                    Button("Zurückgegeben – entfernen", systemImage: "arrow.uturn.backward", role: .destructive) {
                        Reminders.cancelBorrowed(item)
                        trash()
                    }
                    Button("Behalten (in Besitz übernehmen)", systemImage: "checkmark.circle") {
                        Reminders.cancelBorrowed(item)
                        keepBorrowed()
                    }
                }
            }

            if item.isOwned {
                Section("Verkauf") {
                    Toggle("Zu verkaufen", isOn: $item.forSale)
                    Button("Verkaufstext kopieren", systemImage: "doc.on.doc") {
                        Clipboard.copy(item.saleText)
                    }
                    ShareLink("Verkaufstext teilen …", item: item.saleText)
                }

                loanSection
            }

            Section("Notizen") {
                TextEditor(text: $item.notes).frame(minHeight: 60)
            }
        }
        .formStyle(.grouped)
    }

    private func loadTracks() {
        loadingTracks = true; tracksMessage = nil
        Task {
            let t = await TrackList.fetch(discogsID: item.discogsID, barcode: item.barcode, title: item.title, creator: item.creator)
            loadingTracks = false
            if let t { item.tracklist = t } else { tracksMessage = String(localized: "Keine Titelliste gefunden.") }
        }
    }
}
