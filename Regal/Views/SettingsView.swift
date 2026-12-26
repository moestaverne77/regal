import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var ruName = ""
    @State private var discogsToken = ""
    @State private var googleKey = ""
    @State private var googleCX = ""
    @State private var bggToken = ""
    @State private var snapshotMessage: String?
    @State private var momoxUser = ""
    @State private var momoxPassword = ""
    @State private var rawgKey = ""
    @State private var tmdbKey = ""
    @State private var rebrickableKey = ""
    @State private var comicVineKey = ""
    @State private var twitchID = ""
    @State private var twitchSecret = ""
    @AppStorage("ebayMarketplace") private var marketplace = "EBAY_DE"
    @AppStorage("autoRefreshValues") private var autoRefresh = true
    @AppStorage("autoRefreshBatch") private var refreshBatch = 15
    @AppStorage("autoRefreshDays") private var refreshDays = 7
    @AppStorage("iCloudSync") private var iCloudSync = false
    /// Der Direkt-Download (Developer ID) hat keine iCloud-Berechtigung.
    private var noICloud: Bool { SyncMonitor.entitlementStatus?.icloud == false }
    @FocusState private var focus: String?
    @AppStorage("autoBackup") private var autoBackup = true
    @AppStorage("autoUpdateCheck") private var autoUpdateCheck = true
    @ObservedObject private var updater = UpdateChecker.shared
    @AppStorage("phoneScanner") private var phoneScanner = false
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.system
    @State private var askRestart = false
    @AppStorage("phonePairCode") private var phonePairCode = ""
    @Query private var items: [Item]
    @ObservedObject private var receiver = ScanReceiver.shared
    @State private var folderName = AutoBackup.folder?.lastPathComponent
    @State private var backupMessage: String?
    @State private var backupDone: String?
    @Environment(\.modelContext) private var context
    @State private var restoreData: Data?
    @State private var confirmRestore = false
    @State private var askRestorePassword = false
    @State private var restorePasswordInput = ""

    /// Link zur Anmeldung oder Schlüsselvergabe eines Dienstes.
    private func signupLink(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            Label(title, systemImage: "arrow.up.right.square")
        }
    }

    private static func supportLabel(_ name: String) -> String {
        guard name == String(localized: "PayPal") else { return name }
        let suffix = String(localized: " – Kaffee spendieren")
        return name + suffix
    }

    /// Große Überschrift, die Gruppen der Einstellungen (Allgemein, Zugänge, Backup …) klar voneinander trennt.
    private func heading(_ title: LocalizedStringKey, _ symbol: String, _ subtitle: LocalizedStringKey) -> some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol).font(.title).foregroundStyle(.tint).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title2.bold())
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 14)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private static func daysLabel(_ days: Int) -> String {
        if days == 1 { return String(localized: "1 Tag") }
        return String(localized: "\(days) Tage")
    }

    @ViewBuilder private var accessSections: some View {
        if Distribution.isAppStore {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Gefällt dir Regal?", systemImage: "heart.fill")
                        .font(.title3.bold()).foregroundStyle(.pink)
                    Text("Regal ist kostenlos und wird in der Freizeit gepflegt. Wenn dir die App gefällt, freue ich mich über einen Kaffee.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button { DonationPrompt.shared.showTips = true } label: {
                        Label("Regal unterstützen", systemImage: "heart.fill")
                    }
                    .buttonStyle(.borderedProminent).tint(.pink).controlSize(.large)
                }
                .padding(.vertical, 4)
            }
        }
        if !Support.links.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Gefällt dir Regal?", systemImage: "heart.fill")
                        .font(.title3.bold()).foregroundStyle(.pink)
                    Text("Regal ist kostenlos, der Quellcode ist einsehbar, und gepflegt wird es in der Freizeit. Wenn dir die App gefällt, freue ich mich über einen Kaffee.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        ForEach(Support.links) { link in
                            Link(destination: link.url) {
                                Label(Self.supportLabel(link.name), systemImage: link.symbol)
                            }
                            .buttonStyle(.borderedProminent).tint(.pink)
                            .controlSize(.large)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        heading("Allgemein", "gearshape.fill", "Sprache und Darstellung.")
        Section {
            Picker("Sprache", selection: $appLanguage) {
                Text("Systemsprache").tag(AppLanguage.system)
                Text("Deutsch").tag(AppLanguage.de)
                Text("English").tag(AppLanguage.en)
            }
        } header: {
            Text("Darstellung")
        } footer: {
            Text("Regal verwendet die Sprache deines Macs (Deutsch oder Englisch, sonst Englisch). Du kannst sie hier festlegen.")
        }
        heading("Zugänge und Dienste", "key.fill", "Kostenlose Schlüssel und Konten für Cover, Preise, Spiele, Filme und mehr. Alles optional.")
        Section {
            Link(destination: Support.guideURL) {
                Label("Anleitung: alle Zugänge Schritt für Schritt", systemImage: "list.number")
            }
        } footer: {
            Text("Regal funktioniert auch ohne diese Zugänge. Mit den kostenlosen Zugängen unten kommen Spiele, Brettspiele, Preise und mehr Cover dazu. Die Anleitung steht auch unter Hilfe › Regal Hilfe.")
        }
    }

    @ViewBuilder private var serviceSections: some View {
        Section {
            SecureField("Persönlicher Zugriffstoken", text: $discogsToken).id("discogs").focused($focus, equals: "discogs")
            signupLink("Discogs-Konto erstellen", "https://www.discogs.com/users/create")
            signupLink("Token erzeugen (Developers)", "https://www.discogs.com/settings/developers")
        } header: {
            Text("Discogs (LPs und CDs)")
        } footer: {
            Text("Token erzeugen unter discogs.com › Einstellungen › Developers › „Generate new token“. Er dient für die Suche per EAN/Titel, Cover und den Marktplatzpreis. Die Daten liegen im Schlüsselbund.")
        }
        Section {
            TextField("Client-ID (App-ID)", text: $clientID).id("ebay").focused($focus, equals: "ebay")
            SecureField("Client-Secret (Cert-ID)", text: $clientSecret)
            Picker("Marktplatz", selection: $marketplace) {
                Text("eBay Deutschland").tag("EBAY_DE")
                Text("eBay Österreich").tag("EBAY_AT")
                Text("eBay Schweiz").tag("EBAY_CH")
            }
            TextField("RuName (nur zum Einstellen von Angeboten)", text: $ruName).id("ruName").focused($focus, equals: "ruName")
            signupLink("Als eBay-Entwickler registrieren", "https://developer.ebay.com/signin?tab=register")
            signupLink("Schlüssel abrufen (Application Keys)", "https://developer.ebay.com/my/keys")
        } header: {
            Text("eBay-Wertermittlung")
        } footer: {
            Text("Kostenlose Zugangsdaten gibt es im eBay Developer Program (Produktionsschlüssel, Browse API). Der Wert basiert auf aktuellen Angeboten, nicht auf Verkaufspreisen.")
        }
        Section {
            SecureField("API-Schlüssel", text: $googleKey).id("google").focused($focus, equals: "google")
            TextField("Suchmaschinen-ID (cx)", text: $googleCX)
            signupLink("Suchmaschine anlegen (Programmable Search)", "https://programmablesearchengine.google.com/controlpanel/create")
            signupLink("API-Schlüssel erzeugen (Google Cloud)", "https://console.cloud.google.com/apis/credentials")
        } header: {
            Text("Google-Bildersuche (Cover)")
        } footer: {
            Text("Offizielle Schnittstelle, 100 Anfragen pro Tag kostenlos. Lege unter programmablesearchengine.google.com eine Suchmaschine an (Bildersuche aktivieren, „Gesamtes Web durchsuchen“) und erzeuge in der Google Cloud Console einen API-Schlüssel für die „Custom Search API“.")
        }
        Section {
            TextField("Twitch Client-ID", text: $twitchID).id("igdb").focused($focus, equals: "igdb")
            SecureField("Twitch Client-Secret", text: $twitchSecret)
            signupLink("Twitch-Entwicklerkonto anlegen", "https://dev.twitch.tv/login")
            signupLink("Anwendung registrieren (Client-ID und Secret)", "https://dev.twitch.tv/console/apps")
        } header: {
            Text("IGDB (Spiele-Cover)")
        } footer: {
            Text("Kostenlos: Twitch-Entwicklerkonto auf dev.twitch.tv, dort eine Anwendung registrieren. Liefert Box-Cover für PlayStation, Xbox, Nintendo und PC.")
        }
        Section {
            TextField("E-Mail-Adresse", text: $momoxUser).textContentType(.username).id("momox").focused($focus, equals: "momox")
            SecureField("Passwort", text: $momoxPassword)
        } header: {
            Text("momox (Ankauf)")
        } footer: {
            Text("Dein momox-Konto. Die Daten liegen im Schlüsselbund deines Macs und gehen nur an momox.de. Regal speichert sie vorerst nur, für den Abruf von Ankaufspreisen.")
        }
        Section {
            SecureField("BoardGameGeek-Token", text: $bggToken).id("bgg").focused($focus, equals: "bgg")
            signupLink("Anwendung bei BoardGameGeek registrieren", "https://boardgamegeek.com/applications")
        } header: {
            Text("BoardGameGeek (Brettspiele)")
        } footer: {
            Text("Für die Titelsuche nach Brett- und Gesellschaftsspielen. Token nach Antrag bei BoardGameGeek (wird dort geprüft, siehe Hilfe). Daten von [BoardGameGeek](https://boardgamegeek.com). Ohne Token geht die Suche per Strichcode, manuell oder per Foto.")
        }
        Section {
            SecureField("RAWG API-Schlüssel", text: $rawgKey).id("rawg").focused($focus, equals: "rawg")
            signupLink("Kostenlosen Schlüssel bei RAWG holen", "https://rawg.io/apidocs")
        } header: {
            Text("RAWG (Spiele-Suche)")
        } footer: {
            Text("Zweite Quelle für Spiele, auch ältere Plattformen. Kostenloser Schlüssel für nicht-kommerzielle Nutzung unter [rawg.io/apidocs](https://rawg.io/apidocs). Daten von [RAWG](https://rawg.io).")
        }
        Group {
            Section {
                SecureField("TMDB API-Schlüssel", text: $tmdbKey).id("tmdb").focused($focus, equals: "tmdb")
                signupLink("Kostenlosen Schlüssel bei TMDB holen", "https://www.themoviedb.org/settings/api")
            } header: {
                Text("TMDB (Filme)")
            } footer: {
                Text("Titel, Regie, Jahr, Inhalt und Poster für DVDs und Blu-rays, auch nach dem Scannen eines Strichcodes. Kostenloser Schlüssel (API-Schlüssel, nicht der „Lese-Zugriffstoken“) unter [themoviedb.org](https://www.themoviedb.org/settings/api). Dieses Produkt verwendet die TMDB-API, wird aber nicht von TMDB unterstützt oder zertifiziert.")
            }
            Section {
                SecureField("Rebrickable API-Schlüssel", text: $rebrickableKey).id("rebrickable").focused($focus, equals: "rebrickable")
                signupLink("Kostenlosen Schlüssel bei Rebrickable holen", "https://rebrickable.com/api/")
            } header: {
                Text("Rebrickable (LEGO)")
            } footer: {
                Text("Für die Suche nach LEGO-Sets per Name oder Setnummer (Typ „LEGO“). Kostenloser Schlüssel unter [rebrickable.com/api](https://rebrickable.com/api/). Daten von [Rebrickable](https://rebrickable.com).")
            }
            Section {
                SecureField("Comic Vine API-Schlüssel", text: $comicVineKey).id("comicvine").focused($focus, equals: "comicvine")
                signupLink("Kostenlosen Schlüssel bei Comic Vine holen", "https://comicvine.gamespot.com/api/")
            } header: {
                Text("Comic Vine (Comics)")
            } footer: {
                Text("Für die Suche nach Comic-Heften (Typ „Comic“). Kostenloser Schlüssel für nicht-kommerzielle Nutzung unter [comicvine.gamespot.com/api](https://comicvine.gamespot.com/api/). Daten von [Comic Vine](https://comicvine.gamespot.com). Bei Magic und Pokémon (Typ „Sammelkarte“) ist kein Schlüssel nötig: Daten von [Scryfall](https://scryfall.com) und [TCGdex](https://tcgdex.dev).")
            }
        }
    }

    /// Öffnet die Ordnerauswahl (direkt über das Öffnen-Fenster, das im Einstellungsfenster zuverlässiger ist als fileImporter).
    private func chooseBackupFolder(thenBackup: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Wähle den Ordner für die Backups, am besten in iCloud Drive.")
        panel.prompt = String(localized: "Auswählen")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            AutoBackup.setFolder(url)
            folderName = url.lastPathComponent
            if thenBackup { runBackup() }
        }
    }

    /// Wählt eine Backup-Datei und stellt sie nach Rückfrage wieder her.
    private func chooseRestoreFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        panel.message = String(localized: "Wähle die Backup-Datei (Regal-Backup-….json).")
        panel.prompt = String(localized: "Auswählen")
        if let folder = AutoBackup.folder { panel.directoryURL = folder }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            guard let data = try? Data(contentsOf: url) else {
                backupDone = String(localized: "Datei konnte nicht gelesen werden."); return
            }
            restoreData = data
            confirmRestore = true
        }
    }

    /// Nach der Rückfrage: bei verschlüsseltem Backup erst entschlüsseln (gespeichertes Kennwort oder Nachfrage).
    private func startRestore() {
        guard let data = restoreData else { return }
        if BackupCrypto.isEncrypted(data) {
            if let pw = Backup.storedPassword, let plain = try? BackupCrypto.decrypt(data, password: pw) { finishRestore(plain) }
            else { restorePasswordInput = ""; askRestorePassword = true }
        } else {
            finishRestore(data)
        }
    }

    private func openRestorePassword() {
        guard let data = restoreData else { return }
        do { finishRestore(try BackupCrypto.decrypt(data, password: restorePasswordInput)) }
        catch { backupDone = error.localizedDescription }
        restorePasswordInput = ""
    }

    private func finishRestore(_ plain: Data) {
        restoreData = nil
        do {
            backupDone = try Backup.restoreJSON(plain, existing: items, into: context)
            loadCredentials()
            SpotlightIndexer.index(items)
        } catch { backupDone = String(localized: "Import fehlgeschlagen: \(error.localizedDescription)") }
    }

    private func loadCredentials() {
        discogsToken = Keychain.get("discogsToken") ?? ""
        googleKey = Keychain.get("googleCSEKey") ?? ""
        googleCX = Keychain.get("googleCSEID") ?? ""
        bggToken = Keychain.get("bggToken") ?? ""
        momoxUser = Keychain.get("momoxUser") ?? ""
        momoxPassword = Keychain.get("momoxPassword") ?? ""
        rawgKey = Keychain.get("rawgKey") ?? ""
        tmdbKey = Keychain.get("tmdbKey") ?? ""
        rebrickableKey = Keychain.get("rebrickableKey") ?? ""
        comicVineKey = Keychain.get("comicVineKey") ?? ""
        twitchID = Keychain.get("twitchClientID") ?? ""
        twitchSecret = Keychain.get("twitchClientSecret") ?? ""
        clientID = Keychain.get("ebayClientID") ?? ""
        clientSecret = Keychain.get("ebayClientSecret") ?? ""
        ruName = Keychain.get("ebayRuName") ?? ""
    }

    private func runBackup() {
        let message = AutoBackup.run(items, force: true)
        backupMessage = message
        if let message { backupDone = message + (folderName.map { "\n" + String(localized: "Ordner: \($0)") } ?? "") }
    }

    @ViewBuilder private var appSections: some View {
        heading("Preise und Updates", "eurosign.circle.fill", "Automatische Preisabfrage und neue Versionen.")
        if !Distribution.isAppStore {
            Section {
                Toggle("Beim Start nach Updates suchen", isOn: $autoUpdateCheck)
                LabeledContent("Installierte Version", value: UpdateChecker.currentVersion)
                Button(updater.isChecking ? String(localized: "Suche …") : String(localized: "Jetzt nach Updates suchen")) {
                    Task { await updater.check(silent: false) }
                }
                .disabled(updater.isChecking)
            } header: {
                Text("Updates")
            } footer: {
                Text("Neue Versionen erscheinen als Download auf GitHub – du musst nichts selbst bauen.")
            }
        }
        Section {
            Toggle("Preise beim Start automatisch auffrischen", isOn: $autoRefresh)
            if autoRefresh {
                Picker("Pro Start höchstens", selection: $refreshBatch) {
                    ForEach([5, 15, 30, 50, 100, 200], id: \.self) { Text("\($0) Artikel").tag($0) }
                }
                Picker("Nur Preise älter als", selection: $refreshDays) {
                    ForEach([1, 3, 7, 14, 30], id: \.self) { (d: Int) in
                        Text(Self.daysLabel(d)).tag(d)
                    }
                }
            }
        } header: {
            Text("Preise")
        } footer: {
            Text("Regal fragt eBay und Discogs mit Pausen ab, damit die Dienste nicht sperren. Der automatische Abruf startet erst etwa 90 Sekunden nach dem Start, läuft höchstens einmal am Tag und im Hintergrund, damit die App bedienbar bleibt. Alle auf einmal: Mehr › Alle Preise aktualisieren. Eigene Werte werden übersprungen.")
        }
        heading("Backup und Wiederherstellung", "externaldrive.fill", "Sichert Sammlung, Einstellungen und (mit Kennwort) alle Zugänge. Hier stellst du sie auch wieder her.")
        Section {
            Toggle("Täglich automatisch sichern", isOn: $autoBackup).id("backup")
            LabeledContent("Ordner", value: folderName ?? String(localized: "nicht gewählt"))
            HStack {
                Button("Ordner wählen …") { chooseBackupFolder(thenBackup: false) }
                Button("Jetzt sichern") {
                    if folderName == nil { chooseBackupFolder(thenBackup: true) }   // erst Ordner wählen, dann sichern
                    else { runBackup() }
                }
            }
            Button("Backup wiederherstellen …", systemImage: "arrow.counterclockwise") { chooseRestoreFile() }
            if let backupMessage { Text(backupMessage).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Backup")
        } footer: {
            Text("Wähle zuerst einen Ordner, am besten in iCloud Drive. Schreibt eine JSON-Datei mit allen Artikeln, Covern und Verleihdaten in den gewählten Ordner (z. B. iCloud Drive) und behält die letzten \(AutoBackup.keep).")
        }
        BackupPasswordSection()
        Section {
            let points = SafetySnapshot.list()
            LabeledContent("Vorhanden", value: "\(points.count)")
            if let newest = points.first {
                LabeledContent("Neuester", value: newest.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "Sicherungspunkt-", with: ""))
                Button("Verkaufsmarkierungen aus dem neuesten Sicherungspunkt wiederherstellen") {
                    let n = SafetySnapshot.restoreSaleMarks(from: newest, items: items)
                    snapshotMessage = n == 0 ? String(localized: "Nichts zu ergänzen: Alle Markierungen sind schon gesetzt.")
                        : String(localized: "\(n) Verkaufsmarkierungen wiederhergestellt.")
                }
            }
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([SafetySnapshot.folder]) }
            if let snapshotMessage { Text(snapshotMessage).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Sicherungspunkte")
        } footer: {
            Text("Vor Änderungen an mehreren Artikeln auf einmal (Markierungen entfernen, in den Papierkorb legen, löschen) speichert Regal automatisch den Bestand ohne Cover. Die letzten \(SafetySnapshot.keep) bleiben erhalten.")
        }
        heading("Geräte und Synchronisierung", "icloud.fill", "iPhone als Scanner und iCloud-Abgleich.")
        Section {
            Toggle("iPhone als Scanner erlauben", isOn: $phoneScanner).id("scanner")
            if phoneScanner {
                LabeledContent("Kopplungscode") {
                    Text(phonePairCode).font(.title3.monospacedDigit()).textSelection(.enabled)
                }
                LabeledContent("Verbunden mit", value: receiver.phoneName ?? "–")
                Button("Neuen Code erzeugen") { phonePairCode = ScanReceiver.newPairCode() }
            }
        } header: {
            Text("iPhone-Scanner")
        } footer: {
            Text("Installiere die App „Regal Scanner“ (Ziel RegalScanner im Xcode-Projekt) auf dem iPhone, gib dort den Code ein – gescannte Artikel landen direkt im Regal. Beide Geräte müssen im selben WLAN sein.")
        }
        Section {
            Toggle("Über iCloud synchronisieren", isOn: $iCloudSync).id("icloud")
                .disabled(noICloud)
            LabeledContent("Zugangsdaten", value: Keychain.isSynced
                ? String(localized: "über iCloud-Schlüsselbund")
                : String(localized: "nur auf diesem Gerät"))
        } header: {
            Text("Synchronisierung")
        } footer: {
            if noICloud {
                Text("Diese Version (Download von GitHub) arbeitet nur lokal: iCloud-Synchronisierung gibt es in der App-Store-Version von Regal und auf iPhone und iPad. Sicherungen und Export funktionieren auch hier.")
            } else {
                Text("Wirkt nach einem Neustart. Braucht die iCloud-Capability in Xcode (siehe README) und ein Apple-Developer-Konto.")
            }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            settingsForm
                .onChange(of: SettingsRouter.shared.target) { _, t in jump(t, proxy) }
                .task { try? await Task.sleep(for: .milliseconds(350)); jump(SettingsRouter.shared.target, proxy) }
        }
    }

    /// Springt zu einem Eintrag und setzt, wenn es ein Eingabefeld ist, den Cursor hinein.
    private func jump(_ target: String?, _ proxy: ScrollViewProxy) {
        guard let target else { return }
        focus = target
        SettingsRouter.shared.target = nil
        // Erst nach dem Fokus (macOS scrollt das Feld dabei nur knapp ins Bild) mittig ausrichten.
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation { proxy.scrollTo(target, anchor: .center) }
        }
    }

    private var settingsForm: some View {
        Form {
            accessSections
            serviceSections
            appSections
        }
        .formStyle(.grouped)
        // Größe frei änderbar; die Anfangshöhe richtet sich nach dem Bildschirm, der Inhalt scrollt.
        .frame(minWidth: 460, idealWidth: 520, maxWidth: 800,
               minHeight: 320, idealHeight: min(780, (NSScreen.main?.visibleFrame.height ?? 800) - 60), maxHeight: .infinity)
        .background(ScreenFit())
        .confirmationDialog("Backup wiederherstellen?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Wiederherstellen") { startRestore() }
            Button("Abbrechen", role: .cancel) { restoreData = nil }
        } message: {
            Text("Fehlende Artikel und eigene Regale werden ergänzt, vorhandene Artikel bleiben unverändert. Einstellungen und (bei verschlüsselten Backups) Zugangsdaten werden überschrieben.")
        }
        .alert("Backup-Kennwort", isPresented: $askRestorePassword) {
            SecureField("Kennwort", text: $restorePasswordInput)
            Button("Öffnen") { openRestorePassword() }
            Button("Abbrechen", role: .cancel) { restoreData = nil; restorePasswordInput = "" }
        } message: { Text("Dieses Backup ist verschlüsselt. Gib das Kennwort ein, mit dem es gesichert wurde.") }
        .alert("Backup", isPresented: Binding(get: { backupDone != nil }, set: { if !$0 { backupDone = nil } })) {
            Button("OK") {}
        } message: { Text(backupDone ?? "") }
        .onAppear { loadCredentials() }
        .onChange(of: appLanguage) { _, v in
            v.apply()
            askRestart = true
        }
        .alert("Sprache geändert", isPresented: $askRestart) {
            Button("Jetzt neu starten") { AppLanguage.relaunch() }
            Button("Später", role: .cancel) {}
        } message: {
            Text("Regal muss neu gestartet werden, damit die neue Sprache überall gilt.")
        }
        .onChange(of: discogsToken) { _, v in Keychain.set(v, for: "discogsToken") }
        .onChange(of: googleKey) { _, v in Keychain.set(v, for: "googleCSEKey") }
        .onChange(of: googleCX) { _, v in Keychain.set(v, for: "googleCSEID") }
        .onChange(of: bggToken) { _, v in Keychain.set(v, for: "bggToken") }
        .onChange(of: momoxUser) { _, v in Keychain.set(v, for: "momoxUser") }
        .onChange(of: momoxPassword) { _, v in Keychain.set(v, for: "momoxPassword") }
        .onChange(of: rawgKey) { _, v in Keychain.set(v, for: "rawgKey") }
        .onChange(of: tmdbKey) { _, v in Keychain.set(v, for: "tmdbKey") }
        .onChange(of: rebrickableKey) { _, v in Keychain.set(v, for: "rebrickableKey") }
        .onChange(of: comicVineKey) { _, v in Keychain.set(v, for: "comicVineKey") }
        .onChange(of: twitchID) { _, v in Keychain.set(v, for: "twitchClientID") }
        .onChange(of: twitchSecret) { _, v in Keychain.set(v, for: "twitchClientSecret") }
        .onChange(of: clientID) { _, v in Keychain.set(v, for: "ebayClientID") }
        .onChange(of: clientSecret) { _, v in Keychain.set(v, for: "ebayClientSecret") }
        .onChange(of: ruName) { _, v in Keychain.set(v.trimmingCharacters(in: .whitespaces), for: "ebayRuName") }
    }
}

/// Sprache der App: folgt dem System (Deutsch, sonst Englisch) oder wird fest gewählt.
enum AppLanguage: String {
    case system, de, en

    /// Schreibt die Wahl in AppleLanguages; wirkt ab dem nächsten Start.
    func apply() {
        switch self {
        case .system: UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        case .de: UserDefaults.standard.set(["de"], forKey: "AppleLanguages")
        case .en: UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        }
    }

    /// Startet Regal neu.
    static func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
