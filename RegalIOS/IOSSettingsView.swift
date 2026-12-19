import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Artikelliste als CSV-Datei zum Teilen.
struct CSVFile: Transferable {
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
    }

    static func make(from items: [Item]) -> CSVFile {
        func esc(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var lines = ["Titel;Typ;Autor/Interpret;Genre;Verlag/Label;Jahr;EAN/ISBN;Wert;Kaufpreis;Standort;Reihe;Band;Wunschliste"]
        for i in items.sorted(by: { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) {
            let year: String = i.year.map { String($0) } ?? ""
            let value: String = i.valueMedian.map { String(format: "%.2f", $0) } ?? ""
            let paid: String = i.purchasePrice.map { String(format: "%.2f", $0) } ?? ""
            let number: String = i.seriesNumber.map { String($0) } ?? ""
            let wish: String = i.isWishlist ? "ja" : "nein"
            var cols: [String] = [i.title, i.kind.singular, i.creator, i.genre, i.publisher, year, i.barcode]
            cols += [value, paid, i.location, i.series, number, wish]
            lines.append(cols.map(esc).joined(separator: ";"))
        }
        return CSVFile(text: lines.joined(separator: "\n"))
    }
}

struct IOSSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var allItems: [Item]
    @State private var discogs = ""
    @State private var twitchID = ""
    @State private var twitchSecret = ""
    @State private var rawg = ""
    @State private var bgg = ""
    @State private var ebayID = ""
    @State private var ebaySecret = ""
    @State private var encryptedBackup: Data?
    @State private var askBackupPassword = false
    @State private var backupPasswordInput = ""
    @State private var tmdb = ""
    @State private var rebrickable = ""
    @State private var comicVine = ""
    @State private var info: String?
    @ObservedObject private var monitor = SyncMonitor.shared
    @State private var showTips = false
    @State private var shared: SharedFile?
    @State private var importing = false
    @State private var confirmRestore = false
    @State private var showBugReport = false
    @State private var lastBackup: String?

    var body: some View {
        Form {
                Section { MacBenefitsCard() }
                Section { EmptyView() } header: { Label("Zugänge und Dienste", systemImage: "key").font(.title3.bold()).textCase(nil).foregroundStyle(.primary) }
                Section {
                    NavigationLink { AccessHelpView() } label: { Label("Schritt für Schritt: Zugänge einrichten", systemImage: "questionmark.circle") }
                }
                Section {
                    SecureField("Discogs-Token", text: $discogs)
                    Link("Token bei Discogs erzeugen", destination: URL(string: "https://www.discogs.com/settings/developers")!)
                } header: { Text("Discogs (Platten und CDs)") }
                Section {
                    TextField("Client-ID", text: $twitchID).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Client-Secret", text: $twitchSecret)
                    TextField("RAWG-Schlüssel", text: $rawg).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Videospiele (IGDB, RAWG)") }
                Section {
                    SecureField("TMDB API-Schlüssel", text: $tmdb)
                    Link("Kostenlosen Schlüssel bei TMDB holen", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                } header: { Text("TMDB (Filme)") } footer: {
                    Text("Titel, Regie, Jahr, Inhalt und Poster für DVDs und Blu-rays. Dieses Produkt verwendet die TMDB-API, wird aber nicht von TMDB unterstützt oder zertifiziert.")
                }
                Section {
                    SecureField("Rebrickable API-Schlüssel", text: $rebrickable)
                    Link("Kostenlosen Schlüssel bei Rebrickable holen", destination: URL(string: "https://rebrickable.com/api/")!)
                } header: { Text("Rebrickable (LEGO)") } footer: {
                    Text("Für die Suche nach LEGO-Sets per Name oder Setnummer. Daten von [Rebrickable](https://rebrickable.com).")
                }
                Section {
                    SecureField("Comic Vine API-Schlüssel", text: $comicVine)
                    Link("Kostenlosen Schlüssel bei Comic Vine holen", destination: URL(string: "https://comicvine.gamespot.com/api/")!)
                } header: { Text("Comic Vine (Comics)") } footer: {
                    Text("Für die Suche nach Comic-Heften. Kostenloser Schlüssel für nicht-kommerzielle Nutzung. Daten von [Comic Vine](https://comicvine.gamespot.com).")
                }
                Section {
                    SecureField("BoardGameGeek-Token", text: $bgg)
                    Link("Anwendung bei BoardGameGeek registrieren", destination: URL(string: "https://boardgamegeek.com/applications")!)
                } header: { Text("BoardGameGeek (Brettspiele)") } footer: {
                    Text("Daten von [BoardGameGeek](https://boardgamegeek.com).")
                }
                Section {
                    TextField("eBay Client-ID", text: $ebayID).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("eBay Client-Secret", text: $ebaySecret)
                } header: { Text("eBay (Preise)") } footer: {
                    Text("Die Zugangsdaten liegen im Schlüsselbund und werden nur an den jeweiligen Dienst gesendet.")
                }
                Section { EmptyView() } header: { Label("Geräte und Synchronisierung", systemImage: "icloud").font(.title3.bold()).textCase(nil).foregroundStyle(.primary) }
                Section {
                    LabeledContent("Sammlung", value: monitor.accountAvailable ? String(localized: "über iCloud") : String(localized: "nur auf diesem Gerät"))
                    LabeledContent("Zugangsdaten", value: Keychain.isSynced ? String(localized: "über iCloud-Schlüsselbund") : String(localized: "nur auf diesem Gerät"))
                    if let t = monitor.lastSync {
                        LabeledContent("Letzter Abgleich", value: t.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let e = monitor.lastError { Text(e).font(.caption).foregroundStyle(.red) }
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Die Zugangsdaten werden nur übertragen, wenn der iCloud-Schlüsselbund (Einstellungen › [dein Name] › iCloud › Passwörter und Schlüsselbund) eingeschaltet ist. Sie sind Ende-zu-Ende verschlüsselt.")
                }
                Section { EmptyView() } header: { Label("Backup und Wiederherstellung", systemImage: "externaldrive").font(.title3.bold()).textCase(nil).foregroundStyle(.primary) }
                BackupPasswordSection()
                Section("Sammlung") {
                    ShareLink(item: CSVFile.make(from: allItems), preview: SharePreview("Regal.csv")) {
                        Label("Als CSV-Datei exportieren", systemImage: "square.and.arrow.up")
                    }
                    Button("Backup erstellen (JSON mit Covern)", systemImage: "externaldrive") { makeBackup() }
                    if let b = lastBackup { Text(b).font(.caption).foregroundStyle(.secondary) }
                    Button("Backup wiederherstellen …", systemImage: "arrow.counterclockwise") { confirmRestore = true }
                    Button("CSV oder Backup importieren …", systemImage: "square.and.arrow.down") { importing = true }
                    Button("Doppelte Einträge zusammenführen") {
                        let n = Dedup.run(context)
                        info = n == 0 ? String(localized: "Keine Doppelten gefunden.") : String(localized: "\(n) Doppelte zusammengeführt.")
                    }
                }
                Section {
                    Button { showTips = true } label: { Label("Regal unterstützen", systemImage: "heart.fill") }
                        .tint(.pink)
                } footer: {
                    Text("Ein Trinkgeld ist freiwillig und schaltet nichts frei.")
                }
                Section {
                    Link("Datenschutz", destination: URL(string: "https://github.com/moestaverne77/regal/blob/main/PRIVACY.md")!)
                    Button("Fehler melden …", systemImage: "ladybug") { BugReport.captureScreenshot(); showBugReport = true }
                    Link("Projektseite", destination: URL(string: "https://github.com/moestaverne77/regal")!)
                } footer: {
                    Text("Regal synchronisiert deine Sammlung über iCloud mit deinem Mac. Die Sprache stellst du in den iPhone-Einstellungen unter Regal ein.")
                }
            }
            .confirmationDialog("Backup wiederherstellen?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("Backup-Datei wählen …") { importing = true }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Wähle eine Regal-Backup-Datei (.json), z. B. vom Mac per AirDrop oder aus der Dateien-App. Fehlende Artikel werden ergänzt, Einstellungen und Zugänge überschrieben. Ist das Backup verschlüsselt, fragt Regal nach dem Kennwort.")
            }
            .sheet(isPresented: $showTips) { TipJarView() }
            .sheet(isPresented: $showBugReport) { NavigationStack { BugReportView(onDone: { showBugReport = false }).navigationTitle("Fehler melden").navigationBarTitleDisplayMode(.inline) } }
            .sheet(item: $shared) { ShareSheet(url: $0.url) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .commaSeparatedText, .plainText]) { result in
                importFile(result)
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: load)
            .onChange(of: discogs) { _, v in Keychain.set(v, for: "discogsToken") }
            .onChange(of: twitchID) { _, v in Keychain.set(v, for: "twitchClientID") }
            .onChange(of: twitchSecret) { _, v in Keychain.set(v, for: "twitchClientSecret") }
            .onChange(of: rawg) { _, v in Keychain.set(v, for: "rawgKey") }
            .onChange(of: bgg) { _, v in Keychain.set(v, for: "bggToken") }
            .onChange(of: ebayID) { _, v in Keychain.set(v, for: "ebayClientID") }
            .onChange(of: ebaySecret) { _, v in Keychain.set(v, for: "ebayClientSecret") }
            .onChange(of: tmdb) { _, v in Keychain.set(v, for: "tmdbKey") }
            .onChange(of: rebrickable) { _, v in Keychain.set(v, for: "rebrickableKey") }
            .onChange(of: comicVine) { _, v in Keychain.set(v, for: "comicVineKey") }
            .alert("Backup-Kennwort", isPresented: $askBackupPassword) {
                SecureField("Kennwort", text: $backupPasswordInput)
                Button("Öffnen") { openEncryptedBackup() }
                Button("Abbrechen", role: .cancel) { encryptedBackup = nil; backupPasswordInput = "" }
            } message: { Text("Dieses Backup ist verschlüsselt. Gib das Kennwort ein, mit dem es gesichert wurde.") }
            .alert(info ?? "", isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } })) {
                Button("OK", role: .cancel) {}
            }
    }

    private func makeBackup() {
        do {
            let data = try Backup.exportData(allItems)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Regal-Backup.json")
            try data.write(to: url, options: .atomic)
            shared = SharedFile(url: url)
            lastBackup = String(localized: "Letztes Backup: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)). Speichere es über das Teilen-Menü in Dateien oder schicke es per AirDrop an ein anderes Gerät.")
        } catch { info = error.localizedDescription }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var data = try Data(contentsOf: url)
            let isJSON = url.pathExtension.lowercased() == "json"
            if isJSON, BackupCrypto.isEncrypted(data) {
                if let pw = Backup.storedPassword, let plain = try? BackupCrypto.decrypt(data, password: pw) { data = plain }
                else { encryptedBackup = data; backupPasswordInput = ""; askBackupPassword = true; return }
            }
            try finishImport(data, isJSON: isJSON)
        } catch { info = error.localizedDescription }
    }

    private func openEncryptedBackup() {
        guard let data = encryptedBackup else { return }
        do {
            let plain = try BackupCrypto.decrypt(data, password: backupPasswordInput)
            encryptedBackup = nil; backupPasswordInput = ""
            try finishImport(plain, isJSON: true)
        } catch { info = error.localizedDescription }
    }

    private func finishImport(_ data: Data, isJSON: Bool) throws {
        let n: Int
        if isJSON {
            info = try Backup.restoreJSON(data, existing: allItems, into: context)
            load()
            return
        } else {
            n = CSV.importItems(String(decoding: data, as: UTF8.self), into: context)
        }
        info = (n == 0 ? String(localized: "Nichts Neues gefunden.") : String(localized: "\(n) Artikel importiert."))
    }

    private func load() {
        discogs = Keychain.get("discogsToken") ?? ""
        twitchID = Keychain.get("twitchClientID") ?? ""
        twitchSecret = Keychain.get("twitchClientSecret") ?? ""
        rawg = Keychain.get("rawgKey") ?? ""
        bgg = Keychain.get("bggToken") ?? ""
        ebayID = Keychain.get("ebayClientID") ?? ""
        ebaySecret = Keychain.get("ebayClientSecret") ?? ""
        tmdb = Keychain.get("tmdbKey") ?? ""
        rebrickable = Keychain.get("rebrickableKey") ?? ""
        comicVine = Keychain.get("comicVineKey") ?? ""
    }
}
