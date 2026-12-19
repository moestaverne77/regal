# Zugänge einrichten – iOS (Kurzanleitung)

Gleicher Inhalt wie in der App unter Einstellungen › Schritt für Schritt: Zugänge einrichten. Ausführlicher für den Mac: `docs/ZUGAENGE.md`.

## Überblick

Regal funktioniert **ohne jede Anmeldung**: Strichcode-Scan, Bücher, Musik und Wikipedia-Cover sind eingebaut. Alles Weitere schaltest du mit **kostenlosen Zugängen** frei, einzeln und in beliebiger Reihenfolge.

**Empfohlene Reihenfolge:** Discogs (LPs/CDs) → IGDB (Spiele) → TMDB (Filme) → Rest nach Bedarf.

**So trägst du einen Zugang ein:**
1. Tippe in den Einstellungen unter dem Dienst auf den Link (Safari öffnet sich).
2. Melde dich dort an und erzeuge den Schlüssel.
3. Halte den Schlüssel gedrückt, tippe auf **Kopieren**, wechsle zurück zu Regal und füge ihn ins Feld ein.

Die Schlüssel liegen im Schlüsselbund. Behandle sie wie Passwörter und gib sie nicht weiter. Die Webseiten ändern sich gelegentlich, Beschriftungen können abweichen.

**Tipp:** Am Mac geht das Einrichten bequemer. Zugangsdaten kommen dann über den iCloud-Schlüsselbund oder ein Backup aufs iPhone (Einstellungen › Zugangsdaten zeigt, ob sie synchronisiert werden).

## Discogs

**Wofür?** LPs und CDs per Strichcode oder Titel finden, mit Cover und günstigstem Marktplatzpreis. **Kosten:** kostenlos, etwa 5 Minuten.

1. Lege auf discogs.com ein Konto an und bestätige die E-Mail.
2. Öffne in Regal unter **Discogs** den Link **Token bei Discogs erzeugen** (oder discogs.com/settings/developers).
3. Tippe auf **Generate new token**.
4. Kopiere den langen Text (dein persönlicher Zugriffstoken).
5. Füge ihn in Regal in das Feld **Discogs-Token** ein.

**Prüfen:** Suche eine LP oder CD per Titel. Es sollten Treffer mit Cover erscheinen.

**Klappt nicht?** Prüfe, ob der ganze Token ohne Leerzeichen am Ende kopiert wurde. Discogs erlaubt etwa 60 Anfragen pro Minute, dann kurz warten.

## Videospiele (IGDB, RAWG)

**Wofür?** Videospiele per Titel finden, von Game Boy bis PlayStation, mit Cover. **Kosten:** kostenlos, etwa 10 Minuten.

**IGDB (Twitch):**
1. Lege auf twitch.tv ein Konto an.
2. Aktiviere die **Zwei-Faktor-Anmeldung** (Twitch › Einstellungen › Sicherheit und Datenschutz). Twitch verlangt das für Entwickler.
3. Öffne dev.twitch.tv/console/apps und tippe auf **Anwendung registrieren**.
4. Name: z. B. „Regal Spielesuche“. OAuth Redirect URL: `https://localhost`. Kategorie: Application Integration. Client-Typ: **Vertraulich**.
5. Tippe auf **Erstellen**, dann auf **Verwalten**.
6. Kopiere die **Client-ID** und erzeuge mit **Neues Geheimnis** das **Client-Secret** (wird nur einmal angezeigt).
7. Trage beides in Regal unter **Videospiele** ein.

**RAWG (optional, zweite Quelle):** Auf rawg.io/apidocs einen **API Key** anfordern (Konto, kurzes Formular, nicht kommerziell) und in das Feld **RAWG-Schlüssel** einfügen.

**Prüfen:** Suche „Tetris Game Boy“ mit Typ „Spiel“. Es sollten Treffer mit „IGDB“ erscheinen.

**Klappt nicht?** Client-ID und Secret nicht vertauscht? Secret verloren: unter Verwalten ein neues erzeugen.

## TMDB (Filme)

**Wofür?** DVDs und Blu-rays mit Regie, Jahr, Inhalt und Poster. **Kosten:** kostenlos für nicht-kommerzielle Nutzung, etwa 5 Minuten.

1. Lege auf themoviedb.org ein Konto an und bestätige die E-Mail.
2. Öffne in Regal unter **TMDB** den Link zum Schlüssel (themoviedb.org/settings/api).
3. Beantrage einen API-Schlüssel: Typ **Developer**, nicht kommerziell, kurze Beschreibung der App.
4. Kopiere den **API-Schlüssel** (nicht den „API Read Access Token“).
5. Füge ihn in Regal in **TMDB API-Schlüssel** ein.

**Prüfen:** Suche mit Typ „DVD“ einen bekannten Film. Treffer mit „TMDB“ zeigen, dass es klappt.

## Rebrickable und Comic Vine

**Rebrickable (LEGO-Sets per Name oder Nummer, z. B. 75192)**
1. Lege auf rebrickable.com ein Konto an.
2. Öffne in Regal unter **Rebrickable** den Link oder rebrickable.com/api.
3. Kopiere deinen **API-Schlüssel** und füge ihn in Regal ein.

**Comic Vine (Comic-Hefte mit Ausgabe, Jahr und Cover)**
1. Lege auf comicvine.gamespot.com ein Konto an.
2. Öffne in Regal unter **Comic Vine** den Link oder comicvine.gamespot.com/api.
3. Kopiere den **API-Schlüssel** und füge ihn in Regal ein.

Beide sind kostenlos (Comic Vine für nicht-kommerzielle Nutzung), jeweils etwa 5 Minuten. **Sammelkarten** (Magic, Pokémon) brauchen keinen Schlüssel.

## BoardGameGeek

**Wofür?** Brett- und Gesellschaftsspiele per Titel, mit Autor, Verlag, Jahr, Spielerzahl und Schachtelbild. **Kosten:** kostenlos für nicht-kommerzielle Nutzung, etwa 10 Minuten.

1. Lege auf boardgamegeek.com ein Konto an und bestätige die E-Mail.
2. Öffne in Regal unter **BoardGameGeek** den Link **Anwendung bei BoardGameGeek registrieren** (boardgamegeek.com/applications).
3. Registriere eine Anwendung („Regal“, private, nicht-kommerzielle Sammlungs-App) und erzeuge einen **Token**.
4. Kopiere den Token und füge ihn in **BoardGameGeek-Token** ein.

**Prüfen:** Wähle beim Hinzufügen den Typ „Brettspiel“ und suche „Catan“.

**Klappt nicht?** BoardGameGeek hat das Verfahren erst kürzlich eingeführt und prüft Anträge. Folge den Hinweisen auf der Seite. Token abgelaufen: neuen erzeugen. Ohne Token geht es weiter per Strichcode oder von Hand.

## eBay (Preise)

**Wofür?** Marktwert und Preisvergleich aus aktuellen eBay-Angeboten (keine Verkaufspreise). **Kosten:** kostenlos, etwa 20 Minuten. Der aufwendigste Zugang, am Mac bequemer.

1. Lege bei Bedarf ein eBay-Konto an.
2. Registriere dich auf developer.ebay.com mit deinem eBay-Konto als Entwickler und akzeptiere die Bedingungen.
3. Öffne developer.ebay.com/my/keys und erzeuge ein **Production**-Schlüsselpaar (nicht Sandbox), Name z. B. „Regal“.
4. eBay verlangt eine Erklärung zur Löschung von Nutzerkonten. Wähle die Option, dass du **keine eBay-Nutzerdaten speicherst** (Ausnahme beantragen). Regal speichert nur Preise.
5. Kopiere **App ID (Client ID)** und **Cert ID (Client Secret)**.
6. Trage beides in Regal unter **eBay (Preise)** ein.

**Klappt nicht?** Die Ausnahme zur Kontolöschung muss zuerst bestätigt sein. „Keine passenden Angebote“: manche Artikel haben kaum Angebote, suche über Titel statt Strichcode.

