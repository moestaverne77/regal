import PhotosUI
import SwiftData
import SwiftUI

struct ItemDetailView: View {
    @Bindable var item: Item
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var showLend = false
    @State private var confirmDelete = false
    @State private var refreshing = false
    @State private var message: String?
    @State private var manualText = ""
    @FocusState private var manualFocused: Bool
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showCoverSearch = false
    @State private var showCrop = false
    @State private var showSold = false
    @State private var showListing = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("detail3D") private var show3D = true

    var body: some View {
        Form {
            Section {
                if show3D {
                    Item3DView(kind: item.kind, cover: item.coverData, title: item.title, creator: item.creator,
                               pages: item.pageCount, tracks: item.tracklist, summary: item.summary,
                               distance: sizeClass == .regular ? 4.6 : 6.6)
                        .id("\(item.coverData?.count ?? 0)-\(item.kind.rawValue)-\(item.pageCount ?? 0)")
                        .frame(height: sizeClass == .regular ? 560 : 300)
                        .listRowBackground(Color.clear)
                    Text("Mit einem Finger drehen, mit zwei zoomen").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } else {
                    HStack { Spacer(); ItemCoverView(item: item, maxPixel: 900).frame(maxHeight: 260); Spacer() }
                        .listRowBackground(Color.clear)
                }
                Toggle("3D-Ansicht", isOn: $show3D)
            }
            coverSection
            detailsSection
            if item.kind == .lp || item.kind == .cd { TrackListSection(item: item) }
            ownershipSection
            valueSection
            priceOffersSection
            loanSection
            Section("Notizen") {
                TextField("Notizen", text: $item.notes, axis: .vertical).lineLimit(2...8)
            }
            if !item.summary.isEmpty {
                Section("Beschreibung") { Text(item.summary).font(.callout).foregroundStyle(.secondary) }
            }
            if item.kind == .boardgame {
                Text("Daten von [BoardGameGeek](https://boardgamegeek.com)").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Senden …", systemImage: "paperplane") { ItemSender.send([item]) }
                Button("Artikel löschen", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") { manualFocused = false; UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
        }
        .sheet(isPresented: $showLend) { LendSheet(item: item) }
        .sheet(isPresented: $showSold) { IOSSoldSheet(item: item) }
        .sheet(isPresented: $showListing) { IOSListingSheet(item: item) }
        .sheet(isPresented: $showCoverSearch) { CoverSearchSheet(item: item) }
        .sheet(isPresented: $showCrop) { CoverCropSheet(item: item) }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let data = image.jpegData(compressionQuality: 0.9), let small = CoverImage.compress(data) { item.coverData = small }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickedPhoto) { _, new in
            guard let new else { return }
            Task {
                if let data = try? await new.loadTransferable(type: Data.self) { item.coverData = CoverImage.optimized(data) }
                pickedPhoto = nil
            }
        }
        .confirmationDialog(item.isTrashed ? String(localized: "Diesen Artikel endgültig löschen?") : String(localized: "Diesen Artikel in den Papierkorb legen?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(item.isTrashed ? String(localized: "Endgültig löschen") : String(localized: "In den Papierkorb legen"), role: .destructive) {
                dismiss()
                if item.isTrashed { context.delete(item) } else { item.moveToTrash() }
            }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var coverSection: some View {
        Section("Cover") {
            Button("Cover suchen …", systemImage: "photo.on.rectangle.angled") { showCoverSearch = true }
            if CameraPicker.isAvailable {
                Button("Cover fotografieren …", systemImage: "camera") { showCamera = true }
            }
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                Label("Aus Fotos wählen …", systemImage: "photo")
            }
            if let data = item.coverData {
                Button("Zuschneiden …", systemImage: "crop") { showCrop = true }
                HStack {
                    Button("Links drehen", systemImage: "rotate.left") {
                        if let r = CoverImage.rotate(data, turns: -1) { item.coverData = r }
                    }
                    Spacer()
                    Button("Rechts drehen", systemImage: "rotate.right") {
                        if let r = CoverImage.rotate(data, turns: 1) { item.coverData = r }
                    }
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var detailsSection: some View {
        Section("Details") {
            TextField("Titel", text: $item.title, axis: .vertical)
            TextField(item.kind == .book ? String(localized: "Autor") : String(localized: "Interpret / Regie"), text: $item.creator)
            Picker("Typ", selection: $item.kind) {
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
            TextField("Jahr", value: $item.year, format: .number.grouping(.never)).keyboardType(.numberPad)
            TextField("EAN / ISBN", text: $item.barcode).keyboardType(.numbersAndPunctuation)
                .onSubmit { item.barcode = Item.normalizedBarcode(item.barcode) }
            TextField("Standort", text: $item.location)
        }
    }

    private var ownershipSection: some View {
        Section("Besitz") {
            HStack {
                Text("Bewertung")
                Spacer()
                ForEach(1...5, id: \.self) { n in
                    Image(systemName: n <= item.rating ? "star.fill" : "star")
                        .foregroundStyle(.yellow)
                        .onTapGesture { item.rating = (item.rating == n) ? 0 : n }
                }
            }
            Picker("Status", selection: Binding(get: { item.status }, set: { item.apply(status: $0) })) {
                ForEach(ReadStatus.allCases) { Text($0.label(for: item.kind)).tag($0) }
            }
            Picker("Zustand", selection: $item.condition) {
                ForEach(Condition.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Wunschliste", isOn: $item.isWishlist)
            Toggle("Zu verkaufen", isOn: $item.forSale)
            TextField("Kaufpreis", value: $item.purchasePrice, format: .currency(code: "EUR")).keyboardType(.decimalPad)
            if item.isSold {
                LabeledContent("Verkauft", value: [item.soldAt?.formatted(date: .abbreviated, time: .omitted) ?? "",
                                                   item.soldPrice?.formatted(.currency(code: "EUR")) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                Button("Verkauf bearbeiten …", systemImage: "checkmark.seal") { showSold = true }
            } else if item.isOwned {
                Button("Inserat vorbereiten …", systemImage: "square.and.arrow.up") { showListing = true }
                Button("Als verkauft eintragen …", systemImage: "checkmark.seal") { showSold = true }
            }
        }
    }

    private var valueSection: some View {
        Section {
            if let m = item.valueMedian {
                LabeledContent("Geschätzter Wert", value: m.formatted(.currency(code: "EUR")))
                if let low = item.valueLow, let high = item.valueHigh, !item.hasManualValue {
                    LabeledContent("Spanne", value: "\(low.formatted(.currency(code: "EUR"))) – \(high.formatted(.currency(code: "EUR")))")
                }
            }
            TextField("Eigener Wert", text: $manualText, prompt: Text("z. B. 12,50 €"))
                .keyboardType(.decimalPad)
                .focused($manualFocused)
                .onChange(of: manualFocused) { _, focused in if !focused { applyManual() } }
                .onAppear { manualText = item.manualValue.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "" }
            if item.hasManualValue {
                Button("Eigenen Wert entfernen") { item.manualValue = nil; manualText = "" }
            } else {
                Button(refreshing ? String(localized: "Aktualisiere …") : String(localized: "Wert aktualisieren"), systemImage: "arrow.clockwise") {
                    Task {
                        refreshing = true
                        message = await item.refreshValue()
                        refreshing = false
                    }
                }
                .disabled(refreshing)
            }
        } header: {
            Text("Wert")
        } footer: {
            Text("Der eigene Wert wird beim Aktualisieren nicht überschrieben. Entferne ihn, um wieder die Schätzung zu nutzen.")
        }
    }

    @ViewBuilder private var priceOffersSection: some View {
        if item.priceOffers.isEmpty {
            if item.isOwned && !item.barcode.isEmpty {
                Section {
                    MacBenefitsCard()
                } footer: {
                    Text("Ankaufs- und Marktpreise holt Regal am Mac ein und zeigt sie hier an.")
                }
            }
        } else {
            Section {
                ForEach(item.priceOffers, id: \.self) { o in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(o.buyback ? String(localized: "\(o.name) Ankauf") : String(localized: "\(o.name) ab"))
                            Text(o.buyback ? String(localized: "Festpreis, sofort") : String(localized: "Richtwert, günstigstes Angebot"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let u = URL(string: o.url) {
                            Link(o.price.formatted(.currency(code: "EUR")), destination: u).bold()
                        } else {
                            Text(o.price.formatted(.currency(code: "EUR"))).bold()
                        }
                    }
                }
            } header: {
                Text("Ankaufs- und Marktpreise")
            } footer: {
                if let at = item.priceOffersAt { Text("Abgerufen am Mac, \(at.formatted(date: .abbreviated, time: .shortened)).") }
            }
        }
    }

    private func applyManual() {
        let cleaned = manualText.replacingOccurrences(of: "€", with: "").trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { item.manualValue = nil; return }
        if let v = try? Decimal(cleaned, format: .number) { item.manualValue = NSDecimalNumber(decimal: v).doubleValue }
    }

    private var loanSection: some View {
        Section("Verleih") {
            if let loan = item.activeLoan {
                LabeledContent("Verliehen an", value: loan.contactName)
                LabeledContent("Seit", value: loan.lentAt.formatted(date: .abbreviated, time: .omitted))
                if let due = loan.dueAt {
                    LabeledContent("Fällig", value: due.formatted(date: .abbreviated, time: .omitted))
                        .foregroundStyle(loan.isOverdue ? Color.red : Color.primary)
                }
                Button("Zurückgegeben", systemImage: "checkmark.circle") { loan.markReturned() }
            } else if item.isOwned {
                Button("Verleihen …", systemImage: "arrow.right.circle") { showLend = true }
            }
            ForEach(item.pastLoans, id: \.uid) { loan in
                Text("\(loan.contactName) · \(loan.lentAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct LendSheet: View {
    let item: Item
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var contactID: String?
    @State private var due = Calendar.current.date(byAdding: .day, value: 28, to: .now) ?? .now
    @State private var hasDue = true
    @State private var pickContact = false

    var body: some View {
        NavigationStack {
            Form {
                Section("An wen?") {
                    TextField("Name", text: $name)
                    Button("Aus Kontakten wählen …", systemImage: "person.crop.circle") { pickContact = true }
                }
                Section {
                    Toggle("Rückgabedatum", isOn: $hasDue)
                    if hasDue { DatePicker("Fällig am", selection: $due, displayedComponents: .date) }
                } footer: {
                    Text("Am Rückgabetag erinnert dich Regal um 9 Uhr.")
                }
            }
            .navigationTitle("Verleihen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Verleihen") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $pickContact) {
                ContactPicker { n, id in name = n; contactID = id; pickContact = false }
            }
        }
    }

    private func save() {
        let loan = Loan(item: item, contactName: name.trimmingCharacters(in: .whitespaces), contactID: contactID,
                        lentAt: .now, dueAt: hasDue ? due : nil)
        context.insert(loan)
        Reminders.requestAuthorization()
        Reminders.schedule(for: loan)
        dismiss()
    }
}
