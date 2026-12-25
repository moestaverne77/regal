import SwiftData
import SwiftUI

/// Menüleisten-Befehle, die das Hauptfenster ausführt.
enum MenuCommand: Equatable {
    case addManual, photoBook, photoAlbum, importLink, lendScan
    case importFile, exportJSON, exportCSV, exportHTML, exportPDF, exportTemplate, insurance, labels
    case enrich, catalogFill(CatalogProvider), catalogPreview(CatalogProvider), lastReport
    case refreshPrices, checkWishPrices, shrinkCovers, iosPromo
    case lend, findCover, trash, friends
}

/// Jede Auswahl im Menü ist ein neuer Auftrag, auch wenn derselbe Befehl zweimal hintereinander kommt.
struct MenuRequest: Equatable {
    let id = UUID()
    let command: MenuCommand
}

/// Ein einziges, stabiles Objekt für alle Menübefehle des Fensters. Zeigt das Fenster bei jeder Änderung neue Closures,
/// baut macOS das Menü ständig neu auf (Einträge flackern); ein gleichbleibendes Objekt vermeidet das.
@Observable final class MenuActions {
    @ObservationIgnored var addItem: () -> Void = {}
    @ObservationIgnored var batchScan: () -> Void = {}
    @ObservationIgnored var selectAll: () -> Void = {}
    @ObservationIgnored var toggleInfo: () -> Void = {}
    var pending: MenuRequest?
    /// Ausgewählte Artikel; danach richtet sich, was im Menü „Artikel“ verfügbar ist.
    var selected: [Item] = []
    /// Ob die aktuelle Ansicht Regal/Liste zeigt (nicht Statistik, Verkaufssuche …).
    var showsLayout = false

    func send(_ command: MenuCommand) { pending = MenuRequest(command: command) }
}
struct MenuActionsKey: FocusedValueKey { typealias Value = MenuActions }
extension FocusedValues {
    var menuActions: MenuActions? {
        get { self[MenuActionsKey.self] }
        set { self[MenuActionsKey.self] = newValue }
    }
}

/// Fensterweite Befehle, die unabhängig davon gelten, wo gerade der Fokus liegt.
struct ItemViewCommands: Commands {
    @FocusedValue(\.menuActions) private var actions
    @AppStorage("coverShowFull") private var coverShowFull = true
    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Alle Artikel auswählen") { actions?.selectAll() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(actions == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("Informationen ein-/ausblenden") { actions?.toggleInfo() }
                .keyboardShortcut("i", modifiers: [.command, .control])
                .disabled(actions == nil)
        }
        // Vor die Symbolleisten-Einträge, damit der vom System ans Ende gesetzte „Vollbildmodus“ nicht flackert.
        CommandGroup(before: .toolbar) {
            Toggle("Cover vollständig zeigen", isOn: $coverShowFull)
            Divider()
        }
    }
}

struct AddItemCommands: Commands {
    @FocusedValue(\.menuActions) private var actions
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Eintrag …") { actions?.addItem() }
                .keyboardShortcut("n")
                .disabled(actions == nil)
            Button("Serien-Scan …") { actions?.batchScan() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Divider()
            Group {
                Button("Manuell anlegen …") { actions?.send(.addManual) }
                Button("Buch fotografieren (ohne Strichcode) …") { actions?.send(.photoBook) }
                Button("Platte fotografieren (LP/CD) …") { actions?.send(.photoAlbum) }
                Button("Aus Link übernehmen (Shop-Seite, Wunschliste) …") { actions?.send(.importLink) }
                Button("Verleih-Scan (verleihen / zurücknehmen) …") { actions?.send(.lendScan) }
            }
            .disabled(actions == nil)
        }
        CommandGroup(replacing: .importExport) {
            Group {
                Button("Importieren (Backup, Goodreads, Discogs) …") { actions?.send(.importFile) }
                Menu("Exportieren") {
                    Button("Backup exportieren (JSON) …") { actions?.send(.exportJSON) }
                    Button("Als Tabelle exportieren (CSV) …") { actions?.send(.exportCSV) }
                    Button("Als Webseite exportieren (HTML) …") { actions?.send(.exportHTML) }
                    Button("Inventar als PDF exportieren …") { actions?.send(.exportPDF) }
                    Button("Export mit Vorlage (Webseite, Tabelle, Text, eigene) …") { actions?.send(.exportTemplate) }
                    Button("Inventar für die Versicherung (PDF) …") { actions?.send(.insurance) }
                }
            }
            .disabled(actions == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button("Etiketten und Regalschilder drucken …") { actions?.send(.labels) }
                .keyboardShortcut("p")
                .disabled(actions == nil)
        }
    }
}

/// Darstellung-Menü: Ansicht, Sortierung und Größe (wie die Leiste über dem Regal).
struct LayoutCommands: Commands {
    @FocusedValue(\.menuActions) private var actions
    @AppStorage("shelfLayout") private var layout: ShelfLayout = .shelf
    @AppStorage("sortKey") private var sortKey: SortKey = .addedAt
    @AppStorage(ShelfZoom.key) private var zoom = 1.0

    private var available: Bool { actions?.showsLayout == true }

    private func option(_ title: LocalizedStringKey, _ value: ShelfLayout, _ key: KeyEquivalent) -> some View {
        Toggle(title, isOn: Binding(get: { layout == value }, set: { _ in layout = value }))
            .keyboardShortcut(key, modifiers: .command)
            .disabled(!available)
    }

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            option("Regalansicht", .shelf, "1")
            option("3D-Regal", .shelf3D, "2")
            option("Buchrücken", .spines, "3")
            option("Liste", .table, "4")
            Menu("Sortieren nach") {
                Picker("Sortieren nach", selection: $sortKey) {
                    ForEach(SortKey.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            .disabled(!available)
            Button("Größer") { zoom = ShelfZoom.clamp(zoom + 0.15) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(!available || layout == .table)
            Button("Kleiner") { zoom = ShelfZoom.clamp(zoom - 0.15) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!available || layout == .table)
            Divider()
        }
    }
}

/// Menüs „Artikel“ und „Sammlung“. Nicht Verfügbares wird abgeblendet statt ausgeblendet.
struct CollectionCommands: Commands {
    @FocusedValue(\.menuActions) private var actions

    var body: some Commands {
        CommandMenu("Artikel") { ArticleMenu(actions: actions) }
        CommandMenu("Sammlung") {
            Group {
                Button("Fehlende Cover und Daten suchen") { actions?.send(.enrich) }
                Menu("Datenbestand aktualisieren") {
                    ForEach(CatalogProvider.allCases) { p in
                        Button("\(p.name): leere Felder füllen") { actions?.send(.catalogFill(p)) }
                        Button("\(p.name): Vorschau mit Unterschieden …") { actions?.send(.catalogPreview(p)) }
                        Divider()
                    }
                }
                Button("Alle Preise aktualisieren") { actions?.send(.refreshPrices) }
                Button("Wunschlisten-Preise prüfen") { actions?.send(.checkWishPrices) }
                Button("Speicher optimieren (Cover verkleinern)") { actions?.send(.shrinkCovers) }
                Divider()
                Button("Ergebnisse des letzten Durchlaufs …") { actions?.send(.lastReport) }
                    .disabled(WorkTracker.shared.lastReport == nil && WorkTracker.shared.progress == nil)
                Button("Freunde und Freigabe") { actions?.send(.friends) }
                Button("Regal für iPhone und iPad …") { actions?.send(.iosPromo) }
            }
            .disabled(actions == nil)
        }
    }
}

private struct ArticleMenu: View {
    let actions: MenuActions?

    private func statusLabel(_ status: ReadStatus, _ single: Item?) -> String {
        if let single { return status.label(for: single.kind) }
        return status.label(for: .other).replacingOccurrences(of: String(localized: "Offen"), with: String(localized: "Noch offen"))
    }

    var body: some View {
        let targets = (actions?.selected ?? []).filter { $0.modelContext != nil }
        let single = targets.count == 1 ? targets.first : nil
        let none = targets.isEmpty
        let trashed = !none && targets.allSatisfy(\.isTrashed)
        let live = !none && !targets.contains(where: \.isTrashed)
        let sellable = live && targets.allSatisfy { $0.isOwned && !$0.isSold }
        let allWishlist = !none && targets.allSatisfy(\.isWishlist)

        Button("Verleihen …") { actions?.send(.lend) }
            .disabled(!live || single == nil || single?.activeLoan != nil)
        Button("Als zurückgegeben markieren") {
            if let loan = single?.activeLoan { ItemUndo.shared.markReturned(loan) }
        }
        .disabled(!live || single?.activeLoan == nil)
        Divider()
        Button("Senden (AirDrop, Nachrichten, Mail) …") { ItemSender.send(targets) }
            .disabled(!live)
        Button("Cover suchen …") { actions?.send(.findCover) }
            .disabled(!live || single == nil)
        Menu("Typ ändern") {
            ForEach(MediaKind.allCases) { kind in
                Button(kind.singular) {
                    ItemUndo.shared.change(String(localized: "Typ ändern"), targets) { targets.forEach { $0.kind = kind } }
                }
            }
        }
        .disabled(!live)
        Menu("Status setzen") {
            ForEach(ReadStatus.allCases) { st in
                Button(statusLabel(st, single)) {
                    ItemUndo.shared.change(String(localized: "Status ändern"), targets) { targets.forEach { $0.apply(status: st) } }
                }
            }
        }
        .disabled(!live)
        Button("Reihe aus Titel erkennen") {
            ItemUndo.shared.change(String(localized: "Reihe erkennen"), targets) { SeriesInfo.detect(in: targets, overwrite: true) }
        }
        .disabled(!live)
        Button(allWishlist ? String(localized: "In Besitz übernehmen") : String(localized: "Auf die Wunschliste")) {
            ItemUndo.shared.change(String(localized: "Wunschliste ändern"), targets) {
                targets.forEach { $0.isWishlist = !allWishlist }
            }
        }
        .disabled(!live)
        Button("Geliehenes in Besitz übernehmen") {
            ItemUndo.shared.change(String(localized: "In Besitz übernehmen"), targets) { targets.forEach { $0.isBorrowed = false } }
        }
        .disabled(!live || !targets.contains(where: \.isBorrowed))
        Button("Wert aktualisieren") { Task { await WorkTracker.shared.refreshValues(targets) } }
            .disabled(!live)
        Divider()
        Button("Verkaufen") { SellRouter.shared.sell(targets) }
            .disabled(!sellable)
        Button("Als Paket verkaufen …") { SellRouter.shared.bundle = ItemBundle(items: targets) }
            .disabled(!sellable || targets.count < 2)
        Button("Inserat vorbereiten …") { SellRouter.shared.listing = single }
            .disabled(!live || single == nil)
        Button(single?.isSold == true ? String(localized: "Verkauf bearbeiten …") : String(localized: "Als verkauft eintragen …")) { SellRouter.shared.sold = single }
            .disabled(!live || single == nil)
        Divider()
        Button("Wiederherstellen") {
            ItemUndo.shared.change(String(localized: "Wiederherstellen"), targets) { targets.forEach { $0.restoreFromTrash() } }
        }
        .disabled(!trashed)
        Button(trashed ? String(localized: "Endgültig löschen …") : String(localized: "In den Papierkorb legen …")) { actions?.send(.trash) }
            .disabled(!live && !trashed)
    }
}

struct AppMenuCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        // Die Einstellungen sind ein normales Fenster (nicht die Settings-Szene), damit sie in der Größe änderbar sind.
        CommandGroup(replacing: .appSettings) {
            Button("Einstellungen …") { openWindow(id: "settings") }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .appInfo) {
            Button("Über Regal") {
                let credits = NSMutableAttributedString(
                    string: String(localized: "Entwickelt von \(Support.author)\n\(Support.repositoryURL.absoluteString)"),
                    attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
                let para = NSMutableParagraphStyle(); para.alignment = .center
                credits.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: credits.length))
                NSApp.orderFrontStandardAboutPanel(options: [
                    .credits: credits,
                    NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "© 2026 \(Support.author)",
                ])
            }
        }
        CommandGroup(after: .appInfo) {
            if !Distribution.isAppStore {
                Button("Nach Updates suchen …") { Task { await UpdateChecker.shared.check(silent: false) } }
            }
        }
    }
}

/// Fenster-Menü: Hauptfenster wieder öffnen, nachdem es geschlossen wurde (App-Store-Richtlinie 4).
struct MainWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(before: .windowList) {
            Button("Regal-Hauptfenster") { MainWindow.show(openWindow: openWindow) }
                .keyboardShortcut("0", modifiers: .command)
            Divider()
        }
    }
}

enum MainWindow {
    /// Holt das vorhandene Hauptfenster nach vorn oder öffnet es neu, wenn es geschlossen wurde.
    @MainActor static func show(openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}

struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Regal Hilfe") { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
            Button("Einrichtungsassistent …") { openWindow(id: "setup") }
            Divider()
            Link("Feedback senden …", destination: Support.feedbackURL)
            Button("Fehler melden …") { BugReport.captureScreenshot(); openWindow(id: "bugreport") }
            Link("Projektseite auf GitHub", destination: Support.repositoryURL)
            Link("Impressum", destination: Support.impressumURL)
            if !Support.links.isEmpty {
                Divider()
                ForEach(Support.links) { link in
                    Link(destination: link.url) { Label("Regal unterstützen – \(link.name)", systemImage: link.symbol) }
                }
            }
        }
    }
}

@main
struct RegalApp: App {
    @NSApplicationDelegateAdaptor(ShareAppDelegate.self) private var shareDelegate

    init() {
        SyncMonitor.shared.start()
        ClickLog.shared.install()
        // Regal braucht keine Fenster-Tabs; so fehlen im Fenster-Menü die Tab-Einträge immer.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        WindowGroup("Regal", id: "main") {
            RootView()
                .frame(minWidth: 1140, minHeight: 520)
                .modifier(SharingHost())
                .onOpenURL { if ShareInbox.accepts($0) { ShareInbox.shared.open($0) } }
                // Empfangene Dateien im vorhandenen Fenster öffnen, nicht in einem neuen.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .modelContainer(Store.container)
        .commands {
            AddItemCommands()
            SidebarCommands()
            ItemViewCommands()
            LayoutCommands()
            CollectionCommands()
            ToolbarCommands()
            AppMenuCommands()
            MainWindowCommands()
            HelpCommands()
        }

        Window(String(localized: "Regal Hilfe"), id: "help") {
            HelpView()
        }
        .defaultSize(width: 860, height: 560)
        .windowResizability(.contentMinSize)

        Window(String(localized: "Fehler melden"), id: "bugreport") {
            BugReportView()
        }
        .defaultSize(width: 520, height: 640)
        .windowResizability(.contentMinSize)

        Window(String(localized: "Einrichtungsassistent"), id: "setup") {
            SetupAssistantView()
        }
        .defaultSize(width: 760, height: 760)
        .windowResizability(.contentMinSize)

        Window(String(localized: "Einstellungen"), id: "settings") {
            SettingsView()
                .modelContainer(Store.container)
        }
        .defaultSize(width: 520, height: 720)
        .windowResizability(.contentMinSize)
    }
}
