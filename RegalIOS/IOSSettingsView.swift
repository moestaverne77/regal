import SwiftData
import SwiftUI

struct IOSSettingsView: View {
    @Environment(\.modelContext) private var context
    @State private var discogs = ""
    @State private var twitchID = ""
    @State private var twitchSecret = ""
    @State private var rawg = ""
    @State private var bgg = ""
    @State private var ebayID = ""
    @State private var ebaySecret = ""
    @State private var info: String?
    @ObservedObject private var monitor = SyncMonitor.shared

    var body: some View {
        NavigationStack {
            Form {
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
                Section("Sammlung") {
                    Button("Doppelte Einträge zusammenführen") {
                        let n = Dedup.run(context)
                        info = n == 0 ? String(localized: "Keine Doppelten gefunden.") : String(localized: "\(n) Doppelte zusammengeführt.")
                    }
                }
                Section {
                    Link("Datenschutz", destination: URL(string: "https://github.com/moestaverne77/regal/blob/main/PRIVACY.md")!)
                    Link("Projektseite", destination: URL(string: "https://github.com/moestaverne77/regal")!)
                } footer: {
                    Text("Regal synchronisiert deine Sammlung über iCloud mit deinem Mac. Die Sprache stellst du in den iPhone-Einstellungen unter Regal ein.")
                }
            }
            .navigationTitle("Einstellungen")
            .onAppear(perform: load)
            .onChange(of: discogs) { _, v in Keychain.set(v, for: "discogsToken") }
            .onChange(of: twitchID) { _, v in Keychain.set(v, for: "twitchClientID") }
            .onChange(of: twitchSecret) { _, v in Keychain.set(v, for: "twitchClientSecret") }
            .onChange(of: rawg) { _, v in Keychain.set(v, for: "rawgKey") }
            .onChange(of: bgg) { _, v in Keychain.set(v, for: "bggToken") }
            .onChange(of: ebayID) { _, v in Keychain.set(v, for: "ebayClientID") }
            .onChange(of: ebaySecret) { _, v in Keychain.set(v, for: "ebayClientSecret") }
            .alert(info ?? "", isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func load() {
        discogs = Keychain.get("discogsToken") ?? ""
        twitchID = Keychain.get("twitchClientID") ?? ""
        twitchSecret = Keychain.get("twitchClientSecret") ?? ""
        rawg = Keychain.get("rawgKey") ?? ""
        bgg = Keychain.get("bggToken") ?? ""
        ebayID = Keychain.get("ebayClientID") ?? ""
        ebaySecret = Keychain.get("ebayClientSecret") ?? ""
    }
}
