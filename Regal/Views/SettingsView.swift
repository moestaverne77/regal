import SwiftUI

struct SettingsView: View {
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var discogsToken = ""
    @State private var googleKey = ""
    @State private var googleCX = ""
    @State private var twitchID = ""
    @State private var twitchSecret = ""
    @AppStorage("ebayMarketplace") private var marketplace = "EBAY_DE"
    @AppStorage("autoRefreshValues") private var autoRefresh = true
    @AppStorage("iCloudSync") private var iCloudSync = false

    var body: some View {
        Form {
            Section {
                SecureField("Persönlicher Zugriffstoken", text: $discogsToken)
            } header: {
                Text("Discogs (LPs und CDs)")
            } footer: {
                Text("Token erzeugen unter discogs.com › Einstellungen › Developers › „Generate new token“. Er dient für die Suche per EAN/Titel, Cover und den Marktplatzpreis. Die Daten liegen im Schlüsselbund.")
            }
            Section {
                TextField("Client-ID (App-ID)", text: $clientID)
                SecureField("Client-Secret (Cert-ID)", text: $clientSecret)
                Picker("Marktplatz", selection: $marketplace) {
                    Text("eBay Deutschland").tag("EBAY_DE")
                    Text("eBay Österreich").tag("EBAY_AT")
                    Text("eBay Schweiz").tag("EBAY_CH")
                }
            } header: {
                Text("eBay-Wertermittlung")
            } footer: {
                Text("Kostenlose Zugangsdaten gibt es im eBay Developer Program (Produktionsschlüssel, Browse API). Der Wert basiert auf aktuellen Angeboten, nicht auf Verkaufspreisen.")
            }
            Section {
                SecureField("API-Schlüssel", text: $googleKey)
                TextField("Suchmaschinen-ID (cx)", text: $googleCX)
            } header: {
                Text("Google-Bildersuche (Cover)")
            } footer: {
                Text("Offizielle Schnittstelle, 100 Anfragen pro Tag kostenlos. Lege unter programmablesearchengine.google.com eine Suchmaschine an (Bildersuche aktivieren, „Gesamtes Web durchsuchen“) und erzeuge in der Google Cloud Console einen API-Schlüssel für die „Custom Search API“.")
            }
            Section {
                TextField("Twitch Client-ID", text: $twitchID)
                SecureField("Twitch Client-Secret", text: $twitchSecret)
            } header: {
                Text("IGDB (Spiele-Cover)")
            } footer: {
                Text("Kostenlos: Twitch-Entwicklerkonto auf dev.twitch.tv, dort eine Anwendung registrieren. Liefert Box-Cover für PlayStation, Xbox, Nintendo und PC.")
            }
            Section("Preise") {
                Toggle("Preise beim Start automatisch auffrischen", isOn: $autoRefresh)
            }
            Section {
                Toggle("Über iCloud synchronisieren", isOn: $iCloudSync)
            } header: {
                Text("Synchronisierung")
            } footer: {
                Text("Wirkt nach einem Neustart. Braucht die iCloud-Capability in Xcode (siehe README) und ein Apple-Developer-Konto.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 760)
        .onAppear {
            discogsToken = Keychain.get("discogsToken") ?? ""
            googleKey = Keychain.get("googleCSEKey") ?? ""
            googleCX = Keychain.get("googleCSEID") ?? ""
            twitchID = Keychain.get("twitchClientID") ?? ""
            twitchSecret = Keychain.get("twitchClientSecret") ?? ""
            clientID = Keychain.get("ebayClientID") ?? ""
            clientSecret = Keychain.get("ebayClientSecret") ?? ""
        }
        .onChange(of: discogsToken) { _, v in Keychain.set(v, for: "discogsToken") }
        .onChange(of: googleKey) { _, v in Keychain.set(v, for: "googleCSEKey") }
        .onChange(of: googleCX) { _, v in Keychain.set(v, for: "googleCSEID") }
        .onChange(of: twitchID) { _, v in Keychain.set(v, for: "twitchClientID") }
        .onChange(of: twitchSecret) { _, v in Keychain.set(v, for: "twitchClientSecret") }
        .onChange(of: clientID) { _, v in Keychain.set(v, for: "ebayClientID") }
        .onChange(of: clientSecret) { _, v in Keychain.set(v, for: "ebayClientSecret") }
    }
}
