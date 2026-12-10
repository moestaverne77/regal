# Zugänge und Schlüssel einrichten – Schritt für Schritt

Diese Anleitung führt dich durch alle kostenlosen Zugänge, mit denen Regal mehr kann. Du brauchst keinen davon, um zu starten. Dieselbe Anleitung steht in der App unter **Hilfe › Regal Hilfe**.

## Zugänge: Überblick

Regal funktioniert **sofort ohne jede Anmeldung**: Strichcode-Scan, Bücher (Google Books, Open Library), Musik (MusicBrainz, Deezer, iTunes), Wikipedia-Cover und eine Teststufe für allgemeine Produkte (UPCitemdb) sind eingebaut. Alles Weitere schaltest du mit kostenlosen Zugängen frei – jeweils einzeln, jederzeit und in beliebiger Reihenfolge.

| Dienst | Wofür | Aufwand | |
|---|---|---|---|
| Discogs | Platten und CDs finden, Cover, Marktplatzpreis | ca. 5 Min. | empfohlen |
| IGDB (Twitch) | Videospiele per Titel, Game Boy bis PlayStation, Box-Cover | ca. 10 Min. | empfohlen |
| RAWG | Zweite Quelle für Videospiele | ca. 5 Min. | optional |
| BoardGameGeek | Brett- und Gesellschaftsspiele per Titel | ca. 10 Min. | für Brettspiele |
| TMDB | Filme: Regie, Jahr, Inhalt, Poster | ca. 5 Min. | für DVDs und Blu-rays |
| Rebrickable | LEGO-Sets per Name oder Nummer | ca. 5 Min. | für LEGO |
| Comic Vine | Comic-Hefte | ca. 5 Min. | für Comics |
| eBay | Marktwert und Preisvergleich | ca. 20 Min. | für Preise |
| Google-Bildersuche | Zusätzliche Cover | ca. 20 Min. | optional, Verfügbarkeit unsicher |

**Empfohlene Reihenfolge:** Discogs → IGDB → (BoardGameGeek, wenn du Brettspiele hast) → eBay → Rest nach Bedarf.

**Wo trägst du alles ein?** Regal › Einstellungen. Neben jedem Feld stehen Links zur Anmeldung. Deine Zugangsdaten liegen im Schlüsselbund deines Macs und werden nur an den jeweiligen Dienst gesendet.

**Schlüsselbund-Abfrage:** Beim ersten Zugriff fragt macOS nach deinem Passwort. Klicke **Immer erlauben**.

**Wichtig:** Behandle Schlüssel und Secrets wie Passwörter. Gib sie nicht weiter, poste sie nicht in Foren oder Fehlermeldungen. Die Webseiten der Dienste ändern sich gelegentlich; die Schritte unten beschreiben den Stand, den ich kenne – Beschriftungen können abweichen.

## Discogs einrichten

**Wofür?** LPs und CDs per Strichcode oder Titel finden, dazu Cover und der günstigste Angebotspreis auf dem Discogs-Marktplatz.

**Kosten:** kostenlos. **Dauer:** etwa 5 Minuten.

**Das brauchst du:** Eine E-Mail-Adresse.

**So geht's:**
1) Öffne [discogs.com/users/create](https://www.discogs.com/users/create) und lege ein Konto an (Benutzername, E-Mail, Passwort).
2) Bestätige die E-Mail, die Discogs dir schickt.
3) Melde dich an und öffne [discogs.com/settings/developers](https://www.discogs.com/settings/developers).
4) Klicke auf **Generate new token**. Discogs zeigt einen langen Text aus Buchstaben und Zahlen: deinen *persönlichen Zugriffstoken*.
5) Kopiere den Token.

**In Regal eintragen:** Regal › Einstellungen › **Discogs** › Feld „Persönlicher Zugriffstoken“.

**Prüfen:** Suche in Regal eine LP per Strichcode oder Titel (Typ „LP“ oder „CD“). Es sollten Treffer mit Cover erscheinen.

**Wenn etwas nicht klappt:**
• **Keine Treffer:** Prüfe, ob du den ganzen Token kopiert hast (ohne Leerzeichen am Ende).
• **Zu viele Anfragen:** Discogs begrenzt auf etwa 60 Anfragen pro Minute. Kurz warten.

## IGDB (Twitch) einrichten

**Wofür?** Videospiele per Titel finden, von Game Boy und NES über PlayStation und Xbox bis PC, mit Box-Cover, Entwickler, Jahr und Beschreibung. Tipp: „Tetris Game Boy“ bevorzugt die passende Plattform.

**Kosten:** kostenlos. **Dauer:** etwa 10 Minuten.

**Das brauchst du:** Ein Twitch-Konto. Twitch verlangt für Entwickler die **Zwei-Faktor-Anmeldung**.

**So geht's:**
1) Lege auf [twitch.tv](https://www.twitch.tv) ein Konto an oder melde dich an.
2) Aktiviere die Zwei-Faktor-Anmeldung: Twitch › Einstellungen › Sicherheit und Datenschutz › Zwei-Faktor-Authentifizierung einrichten.
3) Öffne [dev.twitch.tv/console/apps](https://dev.twitch.tv/console/apps) und klicke auf **Anwendung registrieren**.
4) **Name:** zum Beispiel „Regal Spielesuche“ (muss bei Twitch einmalig sein; sonst etwas anhängen).
5) **OAuth Redirect URL:** `https://localhost` eintragen und **Hinzufügen** klicken. Sie wird nie benutzt, ist aber Pflicht.
6) **Kategorie:** „Application Integration“. **Client-Typ:** **Vertraulich**.
7) Klicke auf **Erstellen**, dann bei deiner Anwendung auf **Verwalten**.
8) Kopiere die **Client-ID**. Klicke dann auf **Neues Geheimnis** und kopiere das **Client-Secret**. Es wird nur einmal angezeigt.

**In Regal eintragen:** Regal › Einstellungen › **IGDB (Spiele-Cover)** › Twitch Client-ID und Twitch Client-Secret.

**Prüfen:** Suche in Regal „Tetris Game Boy“ (Typ „Spiel“). Du solltest Treffer mit „IGDB · Game Boy …“ sehen.

**Wenn etwas nicht klappt:**
• **Secret verloren:** Unter Verwalten ein neues Geheimnis erzeugen und in Regal ersetzen.
• **Keine Treffer:** Client-ID und Secret nicht vertauscht? Keine Leerzeichen am Rand?

## RAWG einrichten

**Wofür?** Zweite Quelle für Videospiele, ergänzt, was IGDB nicht kennt.

**Kosten:** kostenlos für nicht-kommerzielle Nutzung (mit Quellenangabe, die Regal bereits anzeigt). **Dauer:** etwa 5 Minuten.

**Das brauchst du:** Eine E-Mail-Adresse.

**So geht's:**
1) Öffne [rawg.io/apidocs](https://rawg.io/apidocs) und klicke auf **Get API Key**.
2) Lege ein Konto an und bestätige die E-Mail.
3) Fülle das kurze Formular aus: Projektname („Regal“), Beschreibung („private Sammlungs-App, nicht kommerziell“).
4) Kopiere den angezeigten **API Key**.

**In Regal eintragen:** Regal › Einstellungen › **RAWG (Spiele-Suche)** › RAWG API-Schlüssel.

**Prüfen:** Suche ein Spiel, das IGDB nicht kennt; Treffer mit „RAWG“ als Quelle zeigen, dass es klappt.

**Wenn etwas nicht klappt:**
• **Kommerzielle Nutzung:** Der kostenlose Zugang gilt nur nicht-kommerziell. Siehe die Bedingungen von RAWG.

## TMDB einrichten

**Wofür?** DVDs und Blu-rays per Titel finden, mit Regie, Jahr, Inhalt und Poster. Auch nach dem Scannen eines Strichcodes ergänzt Regal diese Angaben.

**Kosten:** kostenlos für nicht-kommerzielle Nutzung (mit Quellenangabe, die Regal anzeigt). **Dauer:** etwa 5 Minuten.

**So geht's:**
1) Lege auf [themoviedb.org](https://www.themoviedb.org) ein Konto an und bestätige die E-Mail.
2) Öffne [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api) und beantrage einen API-Schlüssel (Typ „Developer“, nicht-kommerziell, kurze Beschreibung der App).
3) Kopiere den **API-Schlüssel** (nicht den „API Read Access Token“).

**In Regal eintragen:** Regal › Einstellungen › **TMDB (Filme)** › TMDB API-Schlüssel.

**Prüfen:** Suche als Typ „DVD“ einen bekannten Film; Treffer mit „TMDB“ als Quelle zeigen, dass es klappt.

## Rebrickable einrichten

**Wofür?** LEGO-Sets per Name oder Setnummer (z. B. 75192) finden, mit Jahr, Teilezahl und Bild.

**Kosten:** kostenlos. **Dauer:** etwa 5 Minuten.

**So geht's:** Konto auf [rebrickable.com](https://rebrickable.com) anlegen, dann unter [rebrickable.com/api](https://rebrickable.com/api/) den persönlichen **API-Schlüssel** kopieren.

**In Regal eintragen:** Regal › Einstellungen › **Rebrickable (LEGO)** › Rebrickable API-Schlüssel.

## Comic Vine einrichten

**Wofür?** Comic-Hefte per Titel finden, mit Ausgabe, Jahr und Cover.

**Kosten:** kostenlos für nicht-kommerzielle Nutzung. **Dauer:** etwa 5 Minuten.

**So geht's:** Konto auf [comicvine.gamespot.com](https://comicvine.gamespot.com) anlegen, dann unter [comicvine.gamespot.com/api](https://comicvine.gamespot.com/api/) den **API-Schlüssel** kopieren.

**In Regal eintragen:** Regal › Einstellungen › **Comic Vine (Comics)** › Comic Vine API-Schlüssel.

**Hinweis Sammelkarten:** Magic (Scryfall) und Pokémon (Pokémon TCG) brauchen keinen Schlüssel.

## BoardGameGeek einrichten

**Wofür?** Brett- und Gesellschaftsspiele per Titel finden, mit Autor, Verlag, Jahr, Spielerzahl, Spieldauer und Schachtel-Bild.

**Kosten:** kostenlos für nicht-kommerzielle Nutzung (mit Quellenangabe). **Dauer:** etwa 10 Minuten.

**Das brauchst du:** Ein BoardGameGeek-Konto. BGG verlangt seit Herbst 2025 für die Schnittstelle einen Zugriffstoken.

**So geht's:**
1) Lege auf [boardgamegeek.com](https://boardgamegeek.com) ein Konto an und bestätige die E-Mail.
2) Öffne [boardgamegeek.com/applications](https://boardgamegeek.com/applications).
3) Registriere eine Anwendung („Regal“, private, nicht-kommerzielle Sammlungs-App) und erzeuge dort einen **Token**.
4) Kopiere den Token.

**In Regal eintragen:** Regal › Einstellungen › **BoardGameGeek (Brettspiele)** › BoardGameGeek-Token.

**Prüfen:** Wähle beim Hinzufügen den Typ „Brettspiel“ und suche „Catan“. Treffer mit „BoardGameGeek“ als Quelle zeigen, dass es klappt.

**Wenn etwas nicht klappt:**
• **Ablauf anders:** BGG hat das Verfahren erst kürzlich eingeführt. Folge den Hinweisen auf der Seite und trage nur den Token ein.
• **Token abgelaufen:** Neuen Token erzeugen und in Regal ersetzen.
• **Ohne Token:** Brettspiele gehen weiter per Strichcode, manuell oder mit „Buch fotografieren“.

## eBay einrichten (Preise)

**Wofür?** Marktwert und Preisvergleich für deine Artikel, abgeleitet aus aktuellen eBay-Angeboten (keine Verkaufspreise).

**Kosten:** kostenlos. **Dauer:** etwa 20 Minuten, der aufwendigste Zugang.

**Das brauchst du:** Ein eBay-Konto.

**So geht's:**
1) Falls nötig, lege ein eBay-Konto an.
2) Öffne [developer.eBay.com](https://developer.ebay.com/signin?tab=register) und registriere dich mit deinem eBay-Konto als Entwickler. Akzeptiere die Lizenzbedingungen.
3) Öffne [developer.ebay.com/my/keys](https://developer.ebay.com/my/keys) („Application Keys“).
4) Erzeuge ein **Production**-Schlüsselpaar (nicht „Sandbox“). Gib einen Namen ein, zum Beispiel „Regal“.
5) eBay verlangt dafür eine Erklärung zum Löschen von Nutzerkonten („Marketplace account deletion“). Wähle die Option, dass du **keine eBay-Nutzerdaten speicherst** (Ausnahme beantragen). Regal speichert nur Preise.
6) Kopiere die **App ID (Client ID)** und die **Cert ID (Client Secret)**.

**In Regal eintragen:** Regal › Einstellungen › **eBay-Wertermittlung** › Client-ID und Client-Secret, dazu den Marktplatz (zum Beispiel eBay Deutschland).

**Prüfen:** Wähle einen Artikel, öffne die **Verkaufssuche** und klicke auf **Preise abrufen**. Es sollten eBay-Preise mit Spanne erscheinen.

**Wenn etwas nicht klappt:**
• **Production-Schlüssel nicht verfügbar:** Die Ausnahme zur Kontolöschung muss zuerst gewählt oder bestätigt sein.
• **„Keine passenden Angebote“:** Suche über Titel und Autor statt Strichcode; manche Artikel haben kaum Angebote.
• Die Oberfläche der eBay-Entwicklerseite ändert sich öfter; die Bezeichnungen können abweichen.

## Google-Bildersuche einrichten

**Wofür?** Zusätzliche Cover-Vorschläge, wenn die anderen Quellen nichts liefern.

**Kosten:** 100 Anfragen pro Tag kostenlos. **Dauer:** etwa 20 Minuten.

**Das brauchst du:** Ein Google-Konto. **Optional:** Google schränkt diese Schnittstelle (Custom Search JSON API) für neue Kunden zeitweise ein. Wenn die Einrichtung nicht klappt, ist das nicht schlimm; die Cover-Suche funktioniert auch ohne.

**So geht's:**
1) Öffne [programmablesearchengine.google.com](https://programmablesearchengine.google.com/controlpanel/create) und lege eine Suchmaschine an.
2) Wähle die Option, das **gesamte Web** zu durchsuchen, und schalte **Bildersuche** ein.
3) Kopiere die **Suchmaschinen-ID** (auch „cx“ genannt).
4) Öffne die [Google Cloud Console](https://console.cloud.google.com/apis/credentials) und lege ein Projekt an.
5) Aktiviere dort die **Custom Search API** (Bibliothek › „Custom Search API“ › Aktivieren).
6) Erzeuge unter „Anmeldedaten“ einen **API-Schlüssel**. Beschränke ihn am besten auf die Custom Search API.
7) Kopiere den API-Schlüssel.

**In Regal eintragen:** Regal › Einstellungen › **Google-Bildersuche (Cover)** › API-Schlüssel und Suchmaschinen-ID (cx).

**Prüfen:** Öffne einen Artikel ohne Cover und klicke auf **Cover suchen …**. Bei den Vorschlägen sollten Google-Treffer auftauchen.

**Wenn etwas nicht klappt:**
• **Fehler 403:** Die Custom Search API ist im Projekt nicht aktiviert oder der Schlüssel darauf beschränkt.
• **Limit erreicht:** Nach 100 Anfragen am Tag ist Schluss, am nächsten Tag geht es weiter.
