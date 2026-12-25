import AppKit
import CoreSpotlight
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum ShelfFilter: Hashable {
    case all, kind(MediaKind), lent, borrowed, wishlist, forSale, sold, valuable, noValue, tag(String), language(String), series(String), readStatus(ReadStatus), smart(String), stats, recommendations, hitFinder, sell, trash, ebayOnline, discogsOnline, friends
}

extension ShelfFilter {
    /// Textform zum Merken der letzten Kategorie über einen Neustart hinweg.
    var stored: String {
        switch self {
        case .all: "all"
        case .kind(let k): "kind:\(k.rawValue)"
        case .lent: "lent"
        case .borrowed: "borrowed"
        case .wishlist: "wishlist"
        case .forSale: "forSale"
        case .sold: "sold"
        case .valuable: "valuable"
        case .noValue: "noValue"
        case .tag(let t): "tag:\(t)"
        case .language(let c): "language:\(c)"
        case .series(let s): "series:\(s)"
        case .readStatus(let r): "readStatus:\(r.rawValue)"
        case .smart(let u): "smart:\(u)"
        case .stats: "stats"
        case .recommendations: "recommendations"
        case .hitFinder: "hitFinder"
        case .sell: "sell"
        case .trash: "trash"
        case .ebayOnline: "ebayOnline"
        case .discogsOnline: "discogsOnline"
        case .friends: "friends"
        }
    }

    init?(stored: String) {
        let parts = stored.split(separator: ":", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "all": self = .all
        case "kind": guard let k = MediaKind(rawValue: arg) else { return nil }; self = .kind(k)
        case "lent": self = .lent
        case "borrowed": self = .borrowed
        case "wishlist": self = .wishlist
        case "forSale": self = .forSale
        case "sold": self = .sold
        case "valuable": self = .valuable
        case "noValue": self = .noValue
        case "tag": self = .tag(arg)
        case "language": self = .language(arg)
        case "series": self = .series(arg)
        case "readStatus": guard let r = ReadStatus(rawValue: arg) else { return nil }; self = .readStatus(r)
        case "smart": self = .smart(arg)
        case "stats": self = .stats
        case "recommendations": self = .recommendations
        case "hitFinder": self = .hitFinder
        case "sell": self = .sell
        case "trash": self = .trash
        case "ebayOnline": self = .ebayOnline
        case "discogsOnline": self = .discogsOnline
        case "friends": self = .friends
        default: return nil
        }
    }

    static func restore() -> ShelfFilter {
        UserDefaults.standard.string(forKey: "lastFilter").flatMap(ShelfFilter.init(stored:)) ?? .all
    }
}

struct WorkDetailRequest: Identifiable {
    let id = UUID()
    var outcome: WorkProgress.Outcome?
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("iCloudSync") private var iCloudSync = false
    @Query(sort: \Item.addedAt, order: .reverse) private var allItems: [Item]
    private var items: [Item] { allItems.filter { !$0.isTrashed } }
    private var trashed: [Item] { allItems.filter(\.isTrashed) }
    @Query private var snapshots: [ValueSnapshot]
    @Query private var smartShelves: [SmartShelf]
    @StateObject private var receiver = ScanReceiver.shared
    @AppStorage("phoneScanner") private var phoneScanner = false
    @AppStorage("phonePairCode") private var phonePairCode = ""
    @AppStorage("autoBackup") private var autoBackup = true
    @Environment(\.openWindow) private var openWindow
    @AppStorage("setupButtonHidden") private var setupButtonHidden = false
    @AppStorage("setupAssistantShown") private var setupShown = false
    @AppStorage("setupManualDone") private var setupManualRaw = ""
    @State private var setupTick = 0
    @State private var showIOSPromo = false
    @State private var shotSaved: (filter: ShelfFilter?, layout: ShelfLayout, selection: Set<PersistentIdentifier>, inspector: Bool)?
    private var setupFraction: Double { _ = setupTick; _ = setupManualRaw; return SetupProgress.fraction }
    @State private var showLendScan = false
    @StateObject private var updater = UpdateChecker.shared
    @StateObject private var donation = DonationPrompt.shared

    @State private var filter: ShelfFilter? = ShelfFilter.restore()
    @State private var selection: Set<PersistentIdentifier> = []
    @State private var showValueChanges = false
    @State private var query = ""
    @AppStorage("sortKey") private var sortKey: SortKey = .addedAt
    @AppStorage("shelfLayout") private var layout: ShelfLayout = .shelf
    @AppStorage("autoRefreshValues") private var autoRefresh = true
    @State private var showInspector = UserDefaults.standard.bool(forKey: "lastShowInspector")
    @State private var showAdd = false
    @State private var loanTarget: Item?
    @State private var coverTarget: Item?
    @State private var photoCoverTarget: Item?
    @State private var viewer: BookViewerRequest?
    @State private var valueChangeCache: [ValueChangeEntry] = []
    @State private var encryptedBackup: Data?
    @State private var askBackupPassword = false
    @State private var backupPasswordInput = ""
    @State private var frameStore = FrameStore()
    @State private var menuActions = MenuActions()
    @State private var workDetail: WorkDetailRequest?
    @State private var deleteTargets: [Item] = []
    @State private var showBatch = false
    @State private var showPhoto = false
    @State private var showAlbum = false
    @State private var showLink = false
    @State private var showTemplateExport = false
    @State private var showLabels = false
    @State private var showInsurance = false
    @State private var addMode: AddItemSheet.Mode = .camera
    @State private var scrollRequest: ScrollRequest?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ShelfZoom.key) private var shelfZoom = 1.0

    @State private var exportDocument = ExportDocument(data: Data())
    @State private var exportType: UTType = .json
    @State private var exportName = "Regal"
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var infoMessage: String?
    @State private var workStatus: String?
    @State private var catalogPreview: CatalogProvider?
    private let work = WorkTracker.shared
    @State private var reorderCoordinator = ReorderCoordinator()

    var body: some View {
        NavigationSplitView {
            SidebarView(items: items, trashedCount: trashed.count, filter: $filter)
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 290)
        } detail: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .syncStatusBar(show: iCloudSync, itemCount: items.count)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frameStore.viewport = $0 }
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        viewBar
                        WorkBarHost(onDetail: { workDetail = WorkDetailRequest(outcome: $0) })
                        if filter == .all && query.isEmpty { IOSPromoCard() }
                    }
                    .background(.bar)
                }
                .onPreferenceChange(ItemFramesKey.self) { frameStore.frames = $0 }
                .task(id: valueChangeKey) {
                    try? await Task.sleep(for: .milliseconds(400))
                    if !Task.isCancelled { valueChangeCache = computeValueChanges() }
                }
                .overlay {
                    if let viewer {
                        let list = visibleItems
                        BookViewerOverlay(request: viewer, infoShown: showInspector,
                                          position: list.firstIndex { $0.uid == viewer.item.uid } ?? 0,
                                          total: max(list.count, 1), onStep: stepBook,
                                          frames: { frameStore.frames }, spineFacing: layout == .spines,
                                          onToggleInfo: { showInspector.toggle() },
                                          onClose: { withAnimation(.easeIn(duration: 0.15)) { self.viewer = nil } })
                    }
                }
                .navigationTitle(title)
                .toolbar(removing: .title)
                .toolbar {
                    // Eigener Titel, damit die Wertänderung farbig sein kann (die System-Titelzeile färbt nicht).
                    ToolbarItem(placement: .navigation) { titleBlock }
                        .sharedBackgroundVisibility(.hidden)
                }
        }
        .onAppear {
            if !setupShown { setupShown = true; openWindow(id: "setup") }      // beim ersten Start den Einrichtungsassistenten zeigen
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in setupTick += 1 }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in setupTick += 1 }
        .onAppear { reorderCoordinator.enabled = sortKey == .manual; reorderCoordinator.base = { visibleItems }
            reorderCoordinator.commit = { commitOrder($0) } }
        .onChange(of: sortKey) { _, k in reorderCoordinator.enabled = k == .manual; reorderCoordinator.reset() }
        .searchable(text: $query, prompt: String(localized: "Regal durchsuchen"))
        .inspector(isPresented: $showInspector) {
            Group {
                if selectedItems.count == 1, let item = selectedItems.first {
                    ItemInspector(item: item, onLend: { loanTarget = item }, onFindCover: { coverTarget = item }, onPhotoCover: { photoCoverTarget = item })
                } else if selectedItems.count > 1 {
                    BulkInspector(items: selectedItems, onDelete: { deleteTargets = selectedItems })
                } else {
                    ContentUnavailableView("Kein Objekt gewählt", systemImage: "books.vertical",
                                           description: Text("Wähle einen Artikel im Regal."))
                }
            }
            .inspectorColumnWidth(min: 270, ideal: 320, max: 440)
        }
        .sheet(isPresented: $showAdd, onDismiss: { addMode = .camera }) {
            AddItemSheet(startAsWishlist: filter == .wishlist, startMode: addMode, startKind: { if case .kind(let k)? = filter { k } else { nil } }()) { item in
                selection = [item.id]
                SpotlightIndexer.index([item])
                Task { _ = await item.refreshValue() }
            }
        }
        .sheet(isPresented: $showBatch) {
            BatchScanSheet(startAsWishlist: filter == .wishlist) { item in
                SpotlightIndexer.index([item])
                Task { _ = await item.refreshValue() }
            }
        }
        .sheet(isPresented: $showAlbum) {
            AlbumPhotoSheet(startAsWishlist: filter == .wishlist, startKind: filter == .kind(.cd) ? .cd : .lp) { item in
                selection = [item.id]
                SpotlightIndexer.index([item])
                Task { _ = await item.refreshValue() }
            }
        }
        .sheet(isPresented: $showPhoto) {
            PhotoCaptureSheet(startAsWishlist: filter == .wishlist) { item in
                selection = [item.id]
                SpotlightIndexer.index([item])
            }
        }
        .sheet(isPresented: $showLendScan) { LendScanSheet() }
        .sheet(isPresented: $showLink) { ImportLinkSheet() }
        .sheet(isPresented: $showTemplateExport) { ExportTemplateSheet(all: items, current: visibleItems) }
        .sheet(isPresented: $showLabels) { LabelSheet(all: items, selected: selectedItems, current: visibleItems) }
        .sheet(isPresented: $showInsurance) { InsuranceSheet(items: items) }
        .sheet(item: $loanTarget) { LoanSheet(item: $0) }
        .sheet(isPresented: $showIOSPromo) { IOSPromoSheet() }
        .sheet(item: $coverTarget) { CoverPickerSheet(item: $0) }
        .sheet(item: $workDetail) { request in WorkReportHost(filter: request.outcome) }
        .sheet(item: $photoCoverTarget) { PhotoCaptureSheet(coverFor: $0) }
        .sheet(item: Bindable(WebPreview.shared).request) { WebPreviewSheet(request: $0) }
        .focusedSceneValue(\.menuActions, menuActions)
        .modifier(MenuSync(actions: menuActions, selected: selectedItems, showsLayout: showsLayoutControls, perform: perform))
        .onChange(of: visibleItems.map(\.id), initial: true) { _, ids in
            menuActions.selectAll = { selection = Set(ids) }
        }
        .onAppear {
            menuActions.toggleInfo = { showInspector.toggle() }
            menuActions.addItem = { showAdd = true }
            menuActions.batchScan = { showBatch = true }
        }
        .onChange(of: filter) { _, new in UserDefaults.standard.set((new ?? .all).stored, forKey: "lastFilter") }
        .onChange(of: showInspector) { _, on in UserDefaults.standard.set(on, forKey: "lastShowInspector") }
        .onChange(of: ScreenshotRouter.shared.step) { _, step in applyScreenshotStep(step) }
        .onChange(of: SellRouter.shared.showSell) { _, go in
            if go { filter = .sell; SellRouter.shared.showSell = false }
        }
        .sheet(item: Bindable(SellRouter.shared).listing) { ListingSheet(item: $0, suggestedPrice: $0.valueMedian) }
        .sheet(item: Bindable(SellRouter.shared).sold) { SoldSheet(item: $0) }
        .sheet(item: Bindable(SellRouter.shared).bundle) { ListingSheet(item: $0.items[0], suggestedPrice: nil, bundle: $0.items) }
        .confirmationDialog(deleteTitle,
                            isPresented: Binding(get: { !deleteTargets.isEmpty }, set: { if !$0 { deleteTargets = [] } }),
                            titleVisibility: .visible) {
            Button(deletesForGood ? String(localized: "Endgültig löschen") : String(localized: "In den Papierkorb legen"), role: .destructive) {
                if deleteTargets.count > 1 { SafetySnapshot.take(allItems, reason: deletesForGood ? "Loeschen" : "Papierkorb") }
                for t in deleteTargets {
                    selection.remove(t.id)
                    Reminders.cancelBorrowed(t)
                    t.loans.forEach(Reminders.cancel)
                    CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [t.uid])
                }
                if deletesForGood {
                    ItemUndo.shared.forget()
                    deleteTargets.forEach { context.delete($0) }
                } else {
                    ItemUndo.shared.change(String(localized: "In den Papierkorb legen"), deleteTargets) { deleteTargets.forEach { $0.moveToTrash() } }
                }
                deleteTargets = []
            }
        }
        .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: exportType,
                      defaultFilename: exportName) { result in
            if case .failure(let e) = result { infoMessage = e.localizedDescription }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .commaSeparatedText]) { result in
            importFile(result)
        }
        .sheet(item: $catalogPreview) { p in
            CatalogPreviewSheet(provider: p, items: items, allItems: allItems) { n in
                infoMessage = String(localized: "\(n) Angaben aus \(p.name) übernommen.")
                SpotlightIndexer.index(items)
            }
        }
        .alert("Backup-Kennwort", isPresented: $askBackupPassword) {
            SecureField("Kennwort", text: $backupPasswordInput)
            Button("Öffnen") { openEncryptedBackup() }
            Button("Abbrechen", role: .cancel) { encryptedBackup = nil; backupPasswordInput = "" }
        } message: { Text("Dieses Backup ist verschlüsselt. Gib das Kennwort ein, mit dem es gesichert wurde.") }
        .alert("Hinweis", isPresented: Binding(get: { infoMessage != nil }, set: { if !$0 { infoMessage = nil } })) {
            Button("OK") {}
        } message: { Text(infoMessage ?? "") }
        .sheet(isPresented: $donation.showTips) { TipJarView() }
        .alert("Gefällt dir Regal?", isPresented: Binding(
            get: { donation.pending && !showAdd && !showBatch && !showPhoto && !showAlbum && !showLendScan },
            set: { if !$0 { donation.later() } })) {
            Button("Kaffee spendieren ☕️") { donation.donate() }
            Button("Später", role: .cancel) { donation.later() }
            Button("Nicht mehr fragen") { donation.neverAgain() }
        } message: {
            if Distribution.isAppStore {
                Text("Du hast schon \(donation.count) Artikel eingescannt – schön! Regal ist kostenlos und wird in der Freizeit gepflegt. Wenn dir die App gefällt, freue ich mich über einen kleinen Kaffee.")
            } else {
                Text("Du hast schon \(donation.count) Artikel eingescannt – schön! Regal ist kostenlos und wird in der Freizeit gepflegt. Wenn dir die App gefällt, freue ich mich über eine kleine Spende per PayPal.")
            }
        }
        .alert(updater.message?.title ?? "", isPresented: Binding(get: { updater.message != nil }, set: { if !$0 { updater.message = nil } }),
               presenting: updater.message) { message in
            if let url = message.downloadURL {
                Button("Herunterladen") { Platform.open(url) }
                Button("Später", role: .cancel) {}
            } else {
                Button("OK") {}
            }
        } message: { Text($0.text) }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let uid = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
               let item = items.first(where: { $0.uid == uid }) {
                filter = .all; query = ""; selection = [item.id]; showInspector = true
            }
        }
        .onChange(of: receiver.lastEvent) { _, event in
            guard let event else { return }
            Task {
                let (item, text) = await PhoneScan.process(event.code, existing: items, context: context)
                receiver.reply(text)
                if let item { SpotlightIndexer.index([item]); _ = await item.refreshValue() }
            }
        }
        .onChange(of: phoneScanner) { _, on in syncReceiver(on) }
        .task {
            ScreenshotMode.install()
            Item.normalizeBarcodes(in: context)
            Dedup.run(context)
            syncReceiver(phoneScanner)
            Task { await updater.checkOnLaunchIfDue() }
            if autoBackup, let message = AutoBackup.run(allItems), message.hasPrefix(String(localized: "Backup fehlgeschlagen")) { infoMessage = message }
            Reminders.resync(items)
            SpotlightIndexer.index(items)
            if !UserDefaults.standard.bool(forKey: "coversShrunkV1") {
                _ = CoverImage.shrinkAll(items)
                UserDefaults.standard.set(true, forKey: "coversShrunkV1")
            }
            // Preis-Rundruf: erst eine Weile nach dem Start (die App soll sofort bedienbar sein), höchstens einmal am Tag,
            // mit niedriger Priorität und langsamem Tempo.
            if autoRefresh {
                Task(priority: .background) {
                    try? await Task.sleep(for: .seconds(90))
                    let last = UserDefaults.standard.object(forKey: "lastAutoRefresh") as? Date
                    guard !(last.map(Calendar.current.isDateInToday) ?? false), work.progress == nil else { return }
                    UserDefaults.standard.set(Date.now, forKey: "lastAutoRefresh")
                    await refreshValues(onlyStale: true)
                }
            }
        }
    }

    // MARK: Inhalt

    @ViewBuilder private var content: some View {
        if filter == .stats {
            StatsView(items: items.filter(\.isOwned), snapshots: snapshots, sold: items.filter(\.isSold))
        } else if filter == .recommendations {
            RecommendationsView(items: items)
        } else if filter == .hitFinder {
            HitFinderView(items: items.filter { $0.trashedAt == nil }, embedded: true)
        } else if filter == .ebayOnline {
            EbayOnlineView(items: items.filter { $0.ebayListingID != nil }, search: query)
        } else if filter == .discogsOnline {
            DiscogsOnlineView(items: items.filter { $0.discogsListingID != nil }, search: query)
        } else if filter == .friends {
            FriendsView(search: query)
        } else if filter == .sell {
            SellView(items: items.filter(\.isOwned))
        } else if filter == .trash {
            VStack(spacing: 0) {
                trashBar
                if visibleItems.isEmpty {
                    ContentUnavailableView("Papierkorb ist leer", systemImage: "trash",
                                           description: Text("Entfernte Artikel landen zuerst hier und können wiederhergestellt werden."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else { shelfContent }
            }
        } else if visibleItems.isEmpty {
            emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            shelfContent
        }
    }

    private var trashBar: some View {
        HStack {
            Text("Hier liegen entfernte Artikel. Endgültig gelöscht werden sie nur von hier aus.")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            Button("Alle wiederherstellen") { ItemUndo.shared.change(String(localized: "Wiederherstellen"), trashed) { trashed.forEach { $0.restoreFromTrash() } } }
                .disabled(trashed.isEmpty)
            Button("Papierkorb leeren …", role: .destructive) { deleteTargets = trashed }
                .disabled(trashed.isEmpty)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder private var emptyState: some View {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Dein Regal ist leer", systemImage: "books.vertical")
                } description: {
                    Text("Halte einen Strichcode vor die Kamera, suche nach Titel, EAN oder ISBN oder importiere eine vorhandene Liste.")
                } actions: {
                    Button("Ersten Artikel hinzufügen") { showAdd = true }.buttonStyle(.borderedProminent)
                    Button("Importieren …") { showImporter = true }
                }
            } else if !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ContentUnavailableView("Nichts in dieser Ansicht", systemImage: "tray")
            }
    }

    @ViewBuilder private var shelfContent: some View {
        shelfLayout
            // Beim Tippen in der Suche gleiten Artikel weich an ihren neuen Platz, statt umzuspringen.
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: shelfItems.map(\.uid))
    }

    @ViewBuilder private var shelfLayout: some View {
            switch layout {
            case .shelf, .shelf3D:
                ShelfGrid(items: shelfItems, selection: $selection, onOpenBook: openBook,
                          onLend: { loanTarget = $0 }, onFindCover: { coverTarget = $0 }, onDelete: { deleteTargets = $0 },
                          perspective: layout == .shelf3D, scrollRequest: scrollRequest,
                          reorder: reorderCoordinator)
            case .spines:
                SpineShelfView(items: shelfItems, selection: $selection, onOpenBook: openBook,
                               onLend: { loanTarget = $0 }, onFindCover: { coverTarget = $0 },
                               onDelete: { deleteTargets = $0 }, scrollRequest: scrollRequest,
                               reorder: reorderCoordinator)
            case .table:
                ItemTable(items: visibleItems, selection: $selection, onOpenBook: openBook,
                          onLend: { loanTarget = $0 }, onFindCover: { coverTarget = $0 }, onDelete: { deleteTargets = $0 })
            }
    }

    private var showsLayoutControls: Bool { filter != .stats && filter != .recommendations && filter != .hitFinder && filter != .sell && filter != .ebayOnline && filter != .discogsOnline && filter != .friends }

    /// Immer sichtbare Leiste über dem Inhalt (die System-Toolbar blendet Symbole sonst ins Überlaufmenü aus).
    private var viewBar: some View {
        HStack(spacing: 12) {
            Menu {
                Button("Einzeln scannen oder suchen …") { addMode = .camera; showAdd = true }
                Button("Manuell anlegen …") { addMode = .manual; showAdd = true }
                Button("Serien-Scan (ohne Bestätigung) …") { showBatch = true }
                Button("Buch fotografieren (ohne Strichcode) …") { showPhoto = true }
                Button("Platte fotografieren (LP/CD) …") { showAlbum = true }
                Button("Aus Link übernehmen (Shop-Seite, Wunschliste) …") { showLink = true }
                Button("Verleih-Scan (verleihen / zurücknehmen) …") { showLendScan = true }
            } label: {
                Label("Hinzufügen", systemImage: "plus")
            } primaryAction: {
                showAdd = true
            }
            .fixedSize()
            .focusEffectDisabled()
            .help("Artikel hinzufügen")
            Spacer()
            if showsLayoutControls {
                Picker("Ansicht", selection: $layout) {
                    Label("Regalansicht", systemImage: "square.grid.2x2").tag(ShelfLayout.shelf)
                    Label("3D-Regal", systemImage: "cube").tag(ShelfLayout.shelf3D)
                    Label("Buchrücken", systemImage: "books.vertical").tag(ShelfLayout.spines)
                    Label("Liste", systemImage: "list.bullet").tag(ShelfLayout.table)
                }
                .pickerStyle(.segmented)
                .labelStyle(.iconOnly)
                .labelsHidden()
                .fixedSize()
                .help("Ansicht: Regal, 3D-Regal, Buchrücken oder Liste")
                if layout != .table {
                    HStack(spacing: 4) {
                        Image(systemName: "photo").imageScale(.small).foregroundStyle(.secondary)
                        Slider(value: $shelfZoom, in: ShelfZoom.range).frame(width: 100).controlSize(.small)
                        Image(systemName: "photo").imageScale(.large).foregroundStyle(.secondary)
                    }
                    .help("Größe der Darstellung (auch mit Zwei-Finger-Zoom auf dem Trackpad, ⌘+ und ⌘−)")
                    .onTapGesture(count: 2) { shelfZoom = 1 }
                }
                Menu("Sortieren", systemImage: "arrow.up.arrow.down") {
                    Picker("Sortieren nach", selection: $sortKey) {
                        ForEach(SortKey.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                .labelStyle(.iconOnly)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Sortieren – „Eigene Reihenfolge“: Artikel im Regal per Ziehen umordnen")
            }
            if !setupButtonHidden || !SetupProgress.canHide(setupFraction) {
                Button { openWindow(id: "setup") } label: {
                    Label("Einrichtung \(Int((setupFraction * 100).rounded())) %", systemImage: "checklist")
                        .foregroundStyle(SetupProgress.color(setupFraction))
                }
                .tint(SetupProgress.color(setupFraction))
                .help("Einrichtungsassistent: zeigt, was du noch einrichten kannst")
                .contextMenu {
                    if SetupProgress.canHide(setupFraction) {
                        Button("Knopf ausblenden") { setupButtonHidden = true }
                    }
                }
            }
            Menu("Mehr", systemImage: "ellipsis.circle") {
                Button("Backup exportieren (JSON) …") { export(json: true) }
                Button("Als Tabelle exportieren (CSV) …") { export(json: false) }
                Button("Als Webseite exportieren (HTML) …") { exportPublished(html: true) }
                Button("Inventar als PDF exportieren …") { exportPublished(html: false) }
                Button("Export mit Vorlage (Webseite, Tabelle, Text, eigene) …") { showTemplateExport = true }
                Button("Inventar für die Versicherung (PDF) …") { showInsurance = true }
                Button("Etiketten und Regalschilder drucken …") { showLabels = true }
                Button("Importieren (Backup, Goodreads, Discogs) …") { showImporter = true }
                Divider()
                Button("Einrichtungsassistent …", systemImage: "checklist") { openWindow(id: "setup") }
                Button("Regal für iPhone und iPad …", systemImage: "ipad.and.iphone") { showIOSPromo = true }
                Divider()
                Button("Fehlende Cover und Daten suchen") { Task { await enrich() } }
                Menu("Datenbestand aktualisieren", systemImage: "arrow.triangle.2.circlepath") {
                    ForEach(CatalogProvider.allCases) { p in
                        Button("\(p.name): leere Felder füllen") { Task { await updateCatalog(p, overwrite: false) } }
                        Button("\(p.name): Vorschau mit Unterschieden …") { catalogPreview = p }
                        Divider()
                    }
                }
                LastReportButton { workDetail = WorkDetailRequest(outcome: nil) }
                Button("Alle Preise aktualisieren") { Task { await refreshValues(onlyStale: false) } }
                Button("Wunschlisten-Preise prüfen") { Task { await checkWishPrices() } }
                Button("Speicher optimieren (Cover verkleinern)") { shrinkCovers() }
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Mehr")
            Button("Informationen", systemImage: "sidebar.trailing") { showInspector.toggle() }
                .labelStyle(.iconOnly)
                .help("Informationen ein-/ausblenden")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Inhalt läuft unter der Leiste durch: eigener Materialhintergrund, damit Buttons lesbar bleiben.
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// Pfeiltasten in der großen Ansicht: zum vorherigen/nächsten Artikel des aktuellen Regals.
    private func stepBook(_ delta: Int) {
        guard let current = viewer else { return }
        let list = visibleItems
        guard let i = list.firstIndex(where: { $0.uid == current.item.uid }), list.indices.contains(i + delta) else { return }
        let next = list[i + delta]
        selection = [next.id]
        // Liegt das nächste Buch (oder das aktuelle) außerhalb des Sichtbereichs, erst das Regal dorthin
        // scrollen, damit Zurückstellen und Herausholen vollständig sichtbar sind.
        if frameStore.isVisible(next.uid) {
            viewer = BookViewerRequest(item: next)
        } else {
            scrollRequest = ScrollRequest(uid: next.uid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                if self.viewer?.item.uid == current.item.uid { self.viewer = BookViewerRequest(item: next) }
            }
        }
    }

    /// App-Store-Bilderstrecke: Ansicht für den Schritt einstellen; nil stellt den vorherigen Zustand wieder her.
    private func applyScreenshotStep(_ step: ScreenshotStep?) {
        guard let step else {
            if let s = shotSaved {
                viewer = nil
                filter = s.filter; layout = s.layout; selection = s.selection; showInspector = s.inspector
                shotSaved = nil
            }
            return
        }
        if shotSaved == nil { shotSaved = (filter, layout, selection, showInspector) }
        viewer = nil
        filter = step.filter
        if let l = step.layout { layout = l }
        let demo = items.first { $0.coverData != nil && $0.isOwned }
        selection = step.inspector ? Set(demo.map { [$0.persistentModelID] } ?? []) : []
        showInspector = step.inspector
        if step.viewer, let demo { openBook(demo, 0) }
    }

    private func openBook(_ item: Item, _ startX: CGFloat) {   // startX wird nicht mehr gebraucht, die Regalposition kommt aus ItemFrames
        selection = [item.id]
        withAnimation(.easeOut(duration: 0.2)) { viewer = BookViewerRequest(item: item) }
    }

    /// Anzeigereihenfolge: Während des Ziehens schon mit dem neuen Platz des gezogenen Artikels.
    private var shelfItems: [Item] {
        sortKey == .manual ? reorderCoordinator.displayed(visibleItems) : visibleItems
    }

    /// Eigene Reihenfolge speichern: Die Artikel der Ansicht verteilen sich neu auf ihre bisherigen Plätze.
    private func commitOrder(_ order: [String]) {
        guard sortKey == .manual else { return }
        let list = visibleItems
        ItemUndo.shared.change(String(localized: "Reihenfolge ändern"), items) { reorder(order, list) }
    }

    private func reorder(_ order: [String], _ list: [Item]) {
        // Eindeutige Plätze sicherstellen (ältere Artikel haben noch keine Reihenfolge).
        let global = items.sorted(by: SortKey.manual.areInIncreasingOrder)
        if Set(global.map(\.manualOrder)).count != global.count {
            for (i, it) in global.enumerated() { it.manualOrder = Double(i) }
        }
        let slots = list.map(\.manualOrder).sorted()
        let byID = Dictionary(list.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        let arranged = order.compactMap { byID[$0] }
        guard arranged.count == list.count else { return }
        for (it, slot) in zip(arranged, slots) { it.manualOrder = slot }
        try? context.save()
    }

    private var selectedItems: [Item] { allItems.filter { selection.contains($0.id) } }

    /// Nur was schon im Papierkorb liegt, wird endgültig gelöscht.
    private var deletesForGood: Bool { !deleteTargets.isEmpty && deleteTargets.allSatisfy(\.isTrashed) }

    private var deleteTitle: String {
        let n = deleteTargets.count
        if deletesForGood {
            return n == 1 ? String(localized: "„\(deleteTargets[0].title)“ endgültig löschen? Das lässt sich nicht rückgängig machen.")
                          : String(localized: "\(n) Artikel endgültig löschen? Das lässt sich nicht rückgängig machen.")
        }
        return n == 1 ? String(localized: "„\(deleteTargets[0].title)“ in den Papierkorb legen?")
                      : String(localized: "\(n) Artikel in den Papierkorb legen?")
    }

    private var visibleItems: [Item] {
        let owned = items.filter(\.isOwned)
        let base: [Item]
        switch filter ?? .all {
        case .all: base = owned
        case .kind(let k): base = owned.filter { $0.kind == k }
        case .lent: base = owned.filter { $0.activeLoan != nil }
        case .borrowed: base = items.filter(\.isBorrowed)
        case .wishlist: base = items.filter(\.isWishlist)
        case .smart(let uid): base = owned.filter { s in smartShelves.first { $0.uid == uid }?.matches(s) ?? false }
        case .forSale: base = owned.filter(\.forSale)
        case .sold: base = items.filter(\.isSold)
        case .valuable: base = owned.filter { ($0.valueMedian ?? 0) >= valuableThreshold }
        case .noValue: base = owned.filter { $0.valueMedian == nil }
        case .tag(let t): base = owned.filter { $0.tags.contains(t) }
        case .language(let code): base = owned.filter { $0.language == code }
        case .series(let name): base = items.filter { SeriesInfo.same($0.series, name) && !$0.isSold && !$0.isBorrowed }
        case .readStatus(let st): base = owned.filter { $0.status == st }
        case .stats, .recommendations, .hitFinder, .sell, .ebayOnline, .discogsOnline, .friends: base = []
        case .trash: base = trashed
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        let filtered = q.isEmpty ? base : base.filter { $0.matches(q) }
        return filtered.sorted(by: sortKey.areInIncreasingOrder)
    }

    private static func statusTitle(_ st: ReadStatus) -> String {
        switch st {
        case .backlog: return String(localized: "Noch offen")
        case .inProgress: return String(localized: "Gerade in Benutzung")
        case .done: return String(localized: "Erledigt")
        default: return String(localized: "Ohne Status")
        }
    }

    private var title: String {
        switch filter ?? .all {
        case .all: String(localized: "Alle Artikel")
        case .kind(let k): k.title
        case .lent: String(localized: "Verleihen")
        case .borrowed: String(localized: "Ausgeliehen")
        case .smart(let uid): smartShelves.first { $0.uid == uid }?.name ?? String(localized: "Regal")
        case .recommendations: String(localized: "Empfehlungen")
        case .hitFinder: String(localized: "Hit-Finder")
        case .sell: String(localized: "Verkaufssuche")
        case .ebayOnline: String(localized: "Bei eBay online")
        case .discogsOnline: String(localized: "Bei Discogs online")
        case .friends: String(localized: "Freunde")
        case .wishlist: String(localized: "Wunschliste")
        case .forSale: String(localized: "Zu verkaufen")
        case .sold: String(localized: "Verkauft")
        case .valuable: String(localized: "Wertvoll")
        case .noValue: String(localized: "Ohne Preis")
        case .tag(let t): t
        case .language(let code): String(localized: "Sprache: \(Languages.name(code))")
        case .series(let name): String(localized: "Reihe: \(name)")
        case .readStatus(let st): Self.statusTitle(st)
        case .stats: String(localized: "Statistik")
        case .trash: String(localized: "Papierkorb")
        }
    }

    /// Artikel, deren Wert sich gegenüber dem Stand vor 30 Tagen geändert hat (aus den gespeicherten Preisständen).
    private var valueChanges: [ValueChangeEntry] {
        valueChangeCache.filter { $0.item.modelContext != nil }     // gelöschte Artikel nie anzeigen
    }

    /// Nur neu berechnen, wenn sich Ansicht, Suche, Artikelzahl oder ein Wert ändert (nicht bei jedem Zeichnen: das lädt die Preisstände aller Artikel).
    private struct ValueChangeKey: Hashable {
        var filter: ShelfFilter?; var query: String; var count: Int; var stamp: Date?
    }
    private var valueChangeKey: ValueChangeKey {
        ValueChangeKey(filter: filter, query: query, count: items.count, stamp: items.compactMap(\.valueUpdatedAt).max())
    }

    private func computeValueChanges() -> [ValueChangeEntry] {
        let ref = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        var out: [ValueChangeEntry] = []
        for item in visibleItems {
            guard let current = item.valueMedian else { continue }
            let snaps = item.snapshots.sorted { $0.date < $1.date }
            guard let base = snaps.last(where: { $0.date <= ref }) ?? snaps.first, snaps.count > 0 else { continue }
            // ohne älteren Stand als heute gibt es keine Veränderung zu zeigen
            guard base.date < Calendar.current.startOfDay(for: .now) else { continue }
            out.append(ValueChangeEntry(item: item, before: base.median, now: current, since: base.date))
        }
        return out
    }

    /// Wertänderung aller angezeigten Artikel, sonst nil.
    private var valueChange: Double? {
        let all = valueChanges
        guard !all.isEmpty else { return nil }
        let d = all.reduce(0) { $0 + $1.now - $1.before }
        return abs(d) >= 0.5 ? d : nil
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).lineLimit(1)
            if let status = workStatus {
                Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } else {
                HStack(spacing: 4) {
                    Text(subtitle).foregroundStyle(.secondary)
                    if let d = valueChange {
                        Button { showValueChanges = true } label: {
                            Text(d.formatted(.currency(code: "EUR").precision(.fractionLength(0)).sign(strategy: .always())))
                                .foregroundStyle(d > 0 ? Color.green : Color.red)
                        }
                        .buttonStyle(.plain)
                        .help("Wertänderung der letzten 30 Tage – klicken für die Liste")
                        .popover(isPresented: $showValueChanges) {
                            ValueChangeList(entries: valueChanges) { item in
                                showValueChanges = false
                                selection = [item.id]
                            }
                        }
                    }
                }
                .font(.caption).lineLimit(1)
            }
        }
    }

    private var subtitle: String {
        if filter == .stats || filter == .recommendations || filter == .hitFinder || filter == .sell || filter == .ebayOnline || filter == .discogsOnline || filter == .friends { return "" }
        let total = visibleItems.compactMap(\.valueMedian).reduce(0, +)
        let count = String(localized: "\(visibleItems.count) Artikel")
        return total > 0 ? String(localized: "\(count) · ca. \(total.formatted(.currency(code: "EUR").precision(.fractionLength(0))))") : count
    }

    // MARK: Aktionen

    private func checkWishPrices() async {
        let n = await work.checkWishPrices(items)
        infoMessage = n == 0 ? String(localized: "Kein Zielpreis erreicht.") : String(localized: "\(n) Wunschlisten-Artikel haben den Zielpreis erreicht.")
    }

    private func perform(_ command: MenuCommand) {
        switch command {
        case .addManual: addMode = .manual; showAdd = true
        case .photoBook: showPhoto = true
        case .photoAlbum: showAlbum = true
        case .importLink: showLink = true
        case .lendScan: showLendScan = true
        case .importFile: showImporter = true
        case .exportJSON: export(json: true)
        case .exportCSV: export(json: false)
        case .exportHTML: exportPublished(html: true)
        case .exportPDF: exportPublished(html: false)
        case .exportTemplate: showTemplateExport = true
        case .insurance: showInsurance = true
        case .labels: showLabels = true
        case .enrich: Task { await enrich() }
        case .catalogFill(let p): Task { await updateCatalog(p, overwrite: false) }
        case .catalogPreview(let p): catalogPreview = p
        case .lastReport: workDetail = WorkDetailRequest(outcome: nil)
        case .refreshPrices: Task { await refreshValues(onlyStale: false) }
        case .checkWishPrices: Task { await checkWishPrices() }
        case .shrinkCovers: shrinkCovers()
        case .iosPromo: showIOSPromo = true
        case .lend: loanTarget = selectedItems.first
        case .findCover: coverTarget = selectedItems.first
        case .trash: deleteTargets = selectedItems
        case .friends: filter = .friends
        }
    }

    private func export(json: Bool) {
        let owned = items
        do {
            exportDocument = ExportDocument(data: json ? try Backup.exportData(allItems) : CSV.export(owned))
            exportType = json ? .json : .commaSeparatedText
            exportName = String(localized: "Regal-\(Date.now.formatted(.iso8601.year().month().day()))")
            showExporter = true
        } catch { infoMessage = error.localizedDescription }
    }

    private func exportPublished(html: Bool) {
        exportDocument = ExportDocument(data: html ? Publishing.html(items) : Publishing.pdf(items))
        exportType = html ? .html : .pdf
        exportName = html ? String(localized: "Mein-Regal") : String(localized: "Regal-Inventar")
        showExporter = true
    }

    private func syncReceiver(_ on: Bool) {
        if on {
            if phonePairCode.count != 6 { phonePairCode = ScanReceiver.newPairCode() }
            receiver.start(pairCode: phonePairCode)
        } else {
            receiver.stop()
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        guard var data = try? Data(contentsOf: url) else { infoMessage = String(localized: "Datei konnte nicht gelesen werden."); return }
        let isJSON = url.pathExtension.lowercased() == "json"
        if isJSON, BackupCrypto.isEncrypted(data) {
            // Erst das gespeicherte Kennwort versuchen, sonst danach fragen.
            if let pw = Backup.storedPassword, let plain = try? BackupCrypto.decrypt(data, password: pw) { data = plain }
            else { encryptedBackup = data; backupPasswordInput = ""; askBackupPassword = true; return }
        }
        finishImport(data, isJSON: isJSON)
    }

    private func openEncryptedBackup() {
        guard let data = encryptedBackup else { return }
        do {
            let plain = try BackupCrypto.decrypt(data, password: backupPasswordInput)
            encryptedBackup = nil; backupPasswordInput = ""
            finishImport(plain, isJSON: true)
        } catch { infoMessage = error.localizedDescription }
    }

    private func finishImport(_ data: Data, isJSON: Bool) {
        do {
            let added: Int
            var extra = ""
            if isJSON {
                added = try Backup.importJSON(data, existing: items, into: context)
                let marks = Backup.restoreSaleMarks(data, existing: allItems)
                let restored = Backup.restoreExtras(data, into: context)
                if !restored.isEmpty { extra = " " + restored }
                if marks > 0 { infoMessage = String(localized: "\(marks) Verkaufsmarkierungen wiederhergestellt.") + extra; if added == 0 { return } }
            } else {
                added = CSV.importItems(String(decoding: data, as: UTF8.self), into: context)
            }
            infoMessage = (added == 0 ? String(localized: "Keine neuen Artikel gefunden.")
                : String(localized: "\(added) Artikel importiert. Über „Mehr › Fehlende Cover und Daten ergänzen“ holst du Cover und Details nach.")) + extra
        } catch { infoMessage = String(localized: "Import fehlgeschlagen: \(error.localizedDescription)") }
    }

    private func shrinkCovers() {
        let saved = CoverImage.shrinkAll(items)
        infoMessage = saved > 0
            ? String(localized: "Cover verkleinert: \(String(format: "%.1f", Double(saved) / 1_048_576)) MB gespart.")
            : String(localized: "Die Cover sind bereits klein genug.")
    }

    private func updateCatalog(_ provider: CatalogProvider, overwrite: Bool) async {
        if overwrite { SafetySnapshot.take(allItems, reason: "Abgleich") }
        guard let result = await work.updateCatalog(items, provider: provider, overwrite: overwrite) else { return }
        infoMessage = result
        SpotlightIndexer.index(items)
    }

    private func enrich() async {
        let n = await work.enrich(items)
        infoMessage = String(localized: "\(n) Artikel ergänzt.")
        SpotlightIndexer.index(items)
    }

    private func refreshValues(onlyStale: Bool) async {
        guard ValueSources.isConfigured else {
            if !onlyStale { infoMessage = ValueError.notConfigured.errorDescription }
            return
        }
        let defaults = UserDefaults.standard
        let days = max(1, defaults.object(forKey: "autoRefreshDays") as? Int ?? 7)
        let batch = max(1, defaults.object(forKey: "autoRefreshBatch") as? Int ?? 15)
        let cutoff = Date.now.addingTimeInterval(-Double(days) * 86_400)
        let todo = items.filter { $0.isOwned && !$0.hasManualValue && (!onlyStale || ($0.valueUpdatedAt ?? .distantPast) < cutoff) }
        await work.refreshValues(Array(todo.prefix(onlyStale ? batch : 200)), pauseMs: onlyStale ? 3000 : 1100)
    }
}

/// Hält das Menü auf dem Stand des Fensters und führt seine Befehle aus. Eigener Modifier, damit der ohnehin
/// große `body` übersetzbar bleibt; hier landet auch der Widerrufen-Stapel des Fensters bei `ItemUndo`.
private struct MenuSync: ViewModifier {
    let actions: MenuActions
    let selected: [Item]
    let showsLayout: Bool
    let perform: @MainActor (MenuCommand) -> Void
    @Environment(\.undoManager) private var undoManager

    func body(content: Content) -> some View {
        content
            .onChange(of: selected.map(\.persistentModelID), initial: true) { actions.selected = selected }
            .onChange(of: showsLayout, initial: true) { _, on in actions.showsLayout = on }
            .onChange(of: actions.pending) { _, request in
                guard let request else { return }
                actions.pending = nil
                perform(request.command)
            }
            .onChange(of: FriendStore.shared.openRequest, initial: true) { _, n in if n > 0 { perform(.friends) } }
            .onChange(of: undoManager, initial: true) { _, manager in ItemUndo.shared.manager = manager }
    }
}
