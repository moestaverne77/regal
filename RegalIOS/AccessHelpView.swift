import SwiftUI

struct IOSHelpTopic: Identifiable, Hashable {
    let title: String
    let symbol: String
    let text: String
    var id: String { symbol + title }
}

/// Schritt-für-Schritt-Anleitung zu den Zugängen (Einstellungen › Schritt für Schritt: Zugänge einrichten).
struct AccessHelpView: View {
    var body: some View {
        List(AccessHelpView.topics) { topic in
            NavigationLink {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(LocalizedStringKey(topic.text)).lineSpacing(4).textSelection(.enabled)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .navigationTitle(topic.title)
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                Label(topic.title, systemImage: topic.symbol)
            }
        }
        .navigationTitle("Anleitung: Zugänge")
        .navigationBarTitleDisplayMode(.inline)
    }

    static let topics: [IOSHelpTopic] = [
    IOSHelpTopic(title: String(localized: "Überblick"), symbol: "list.bullet", text: String(localized: "Regal funktioniert **ohne jede Anmeldung**: Strichcode-Scan, Bücher, Musik und Wikipedia-Cover sind eingebaut. Alles Weitere schaltest du mit **kostenlosen Zugängen** frei, einzeln und in beliebiger Reihenfolge.\n\n**Empfohlene Reihenfolge:** Discogs (LPs/CDs) → IGDB (Spiele) → TMDB (Filme) → Rest nach Bedarf.\n\n**So trägst du einen Zugang ein:**\n1. Tippe in den Einstellungen unter dem Dienst auf den Link (Safari öffnet sich).\n2. Melde dich dort an und erzeuge den Schlüssel.\n3. Halte den Schlüssel gedrückt, tippe auf **Kopieren**, wechsle zurück zu Regal und füge ihn ins Feld ein.\n\nDie Schlüssel liegen im Schlüsselbund. Behandle sie wie Passwörter und gib sie nicht weiter. Die Webseiten ändern sich gelegentlich, Beschriftungen können abweichen.\n\n**Tipp:** Am Mac geht das Einrichten bequemer. Zugangsdaten kommen dann über den iCloud-Schlüsselbund oder ein Backup aufs iPhone (Einstellungen › Zugangsdaten zeigt, ob sie synchronisiert werden).")),
    IOSHelpTopic(title: String(localized: "Discogs"), symbol: "opticaldisc", text: String(localized: "**Wofür?** LPs und CDs per Strichcode oder Titel finden, mit Cover und günstigstem Marktplatzpreis. **Kosten:** kostenlos, etwa 5 Minuten.\n\n1. Lege auf discogs.com ein Konto an und bestätige die E-Mail.\n2. Öffne in Regal unter **Discogs** den Link **Token bei Discogs erzeugen** (oder discogs.com/settings/developers).\n3. Tippe auf **Generate new token**.\n4. Kopiere den langen Text (dein persönlicher Zugriffstoken).\n5. Füge ihn in Regal in das Feld **Discogs-Token** ein.\n\n**Prüfen:** Suche eine LP oder CD per Titel. Es sollten Treffer mit Cover erscheinen.\n\n**Klappt nicht?** Prüfe, ob der ganze Token ohne Leerzeichen am Ende kopiert wurde. Discogs erlaubt etwa 60 Anfragen pro Minute, dann kurz warten.")),
    IOSHelpTopic(title: String(localized: "Videospiele (IGDB, RAWG)"), symbol: "gamecontroller", text: String(localized: "**Wofür?** Videospiele per Titel finden, von Game Boy bis PlayStation, mit Cover. **Kosten:** kostenlos, etwa 10 Minuten.\n\n**IGDB (Twitch):**\n1. Lege auf twitch.tv ein Konto an.\n2. Aktiviere die **Zwei-Faktor-Anmeldung** (Twitch › Einstellungen › Sicherheit und Datenschutz). Twitch verlangt das für Entwickler.\n3. Öffne dev.twitch.tv/console/apps und tippe auf **Anwendung registrieren**.\n4. Name: z. B. „Regal Spielesuche“. OAuth Redirect URL: `https://localhost`. Kategorie: Application Integration. Client-Typ: **Vertraulich**.\n5. Tippe auf **Erstellen**, dann auf **Verwalten**.\n6. Kopiere die **Client-ID** und erzeuge mit **Neues Geheimnis** das **Client-Secret** (wird nur einmal angezeigt).\n7. Trage beides in Regal unter **Videospiele** ein.\n\n**RAWG (optional, zweite Quelle):** Auf rawg.io/apidocs einen **API Key** anfordern (Konto, kurzes Formular, nicht kommerziell) und in das Feld **RAWG-Schlüssel** einfügen.\n\n**Prüfen:** Suche „Tetris Game Boy“ mit Typ „Spiel“. Es sollten Treffer mit „IGDB“ erscheinen.\n\n**Klappt nicht?** Client-ID und Secret nicht vertauscht? Secret verloren: unter Verwalten ein neues erzeugen.")),
    IOSHelpTopic(title: String(localized: "TMDB (Filme)"), symbol: "film", text: String(localized: "**Wofür?** DVDs und Blu-rays mit Regie, Jahr, Inhalt und Poster. **Kosten:** kostenlos für nicht-kommerzielle Nutzung, etwa 5 Minuten.\n\n1. Lege auf themoviedb.org ein Konto an und bestätige die E-Mail.\n2. Öffne in Regal unter **TMDB** den Link zum Schlüssel (themoviedb.org/settings/api).\n3. Beantrage einen API-Schlüssel: Typ **Developer**, nicht kommerziell, kurze Beschreibung der App.\n4. Kopiere den **API-Schlüssel** (nicht den „API Read Access Token“).\n5. Füge ihn in Regal in **TMDB API-Schlüssel** ein.\n\n**Prüfen:** Suche mit Typ „DVD“ einen bekannten Film. Treffer mit „TMDB“ zeigen, dass es klappt.")),
    IOSHelpTopic(title: String(localized: "Rebrickable und Comic Vine"), symbol: "square.grid.3x3", text: String(localized: "**Rebrickable (LEGO-Sets per Name oder Nummer, z. B. 75192)**\n1. Lege auf rebrickable.com ein Konto an.\n2. Öffne in Regal unter **Rebrickable** den Link oder rebrickable.com/api.\n3. Kopiere deinen **API-Schlüssel** und füge ihn in Regal ein.\n\n**Comic Vine (Comic-Hefte mit Ausgabe, Jahr und Cover)**\n1. Lege auf comicvine.gamespot.com ein Konto an.\n2. Öffne in Regal unter **Comic Vine** den Link oder comicvine.gamespot.com/api.\n3. Kopiere den **API-Schlüssel** und füge ihn in Regal ein.\n\nBeide sind kostenlos (Comic Vine für nicht-kommerzielle Nutzung), jeweils etwa 5 Minuten. **Sammelkarten** (Magic, Pokémon) brauchen keinen Schlüssel.")),
    IOSHelpTopic(title: String(localized: "BoardGameGeek"), symbol: "dice", text: String(localized: "**Wofür?** Brett- und Gesellschaftsspiele per Titel, mit Autor, Verlag, Jahr, Spielerzahl und Schachtelbild. **Kosten:** kostenlos für nicht-kommerzielle Nutzung, etwa 10 Minuten.\n\n1. Lege auf boardgamegeek.com ein Konto an und bestätige die E-Mail.\n2. Öffne in Regal unter **BoardGameGeek** den Link **Anwendung bei BoardGameGeek registrieren** (boardgamegeek.com/applications).\n3. Registriere eine Anwendung („Regal“, private, nicht-kommerzielle Sammlungs-App) und erzeuge einen **Token**.\n4. Kopiere den Token und füge ihn in **BoardGameGeek-Token** ein.\n\n**Prüfen:** Wähle beim Hinzufügen den Typ „Brettspiel“ und suche „Catan“.\n\n**Klappt nicht?** BoardGameGeek hat das Verfahren erst kürzlich eingeführt und prüft Anträge. Folge den Hinweisen auf der Seite. Token abgelaufen: neuen erzeugen. Ohne Token geht es weiter per Strichcode oder von Hand.")),
    IOSHelpTopic(title: String(localized: "eBay (Preise)"), symbol: "eurosign.circle", text: String(localized: "**Wofür?** Marktwert und Preisvergleich aus aktuellen eBay-Angeboten (keine Verkaufspreise). **Kosten:** kostenlos, etwa 20 Minuten. Der aufwendigste Zugang, am Mac bequemer.\n\n1. Lege bei Bedarf ein eBay-Konto an.\n2. Registriere dich auf developer.ebay.com mit deinem eBay-Konto als Entwickler und akzeptiere die Bedingungen.\n3. Öffne developer.ebay.com/my/keys und erzeuge ein **Production**-Schlüsselpaar (nicht Sandbox), Name z. B. „Regal“.\n4. eBay verlangt eine Erklärung zur Löschung von Nutzerkonten. Wähle die Option, dass du **keine eBay-Nutzerdaten speicherst** (Ausnahme beantragen). Regal speichert nur Preise.\n5. Kopiere **App ID (Client ID)** und **Cert ID (Client Secret)**.\n6. Trage beides in Regal unter **eBay (Preise)** ein.\n\n**Klappt nicht?** Die Ausnahme zur Kontolöschung muss zuerst bestätigt sein. „Keine passenden Angebote“: manche Artikel haben kaum Angebote, suche über Titel statt Strichcode."))
    ]
}
