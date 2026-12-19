# Einrichtungsassistent iOS – Schritte

Gleicher Inhalt wie in der App (Einstellungen › Einrichtungsassistent). Ausführlicher für den Mac: `docs/ZUGAENGE.md`.

## Discogs-Token (ca. 5 Min.)

Platten und CDs finden, mit Cover und Marktplatzpreis.

1. Lege auf discogs.com ein kostenloses Konto an und bestätige die E-Mail.
2. Tippe auf **Token erzeugen** und melde dich an.
3. Tippe auf **Generate new token** und kopiere den langen Text (halten, dann **Kopieren**).
4. Wechsle zurück zu Regal und füge ihn in den Einstellungen bei **Discogs** ein.

## Videospiele (IGDB) (ca. 10 Min.)

Spiele von Game Boy bis PlayStation per Titel, mit Cover.

1. Lege auf twitch.tv ein Konto an und aktiviere die **Zwei-Faktor-Anmeldung** (Einstellungen › Sicherheit und Datenschutz). Twitch verlangt das für Entwickler.
2. Öffne die Twitch-Konsole und tippe auf **Anwendung registrieren**.
3. Name z. B. „Regal Spielesuche“. OAuth Redirect URL: `https://localhost`. Kategorie: Application Integration. Client-Typ: **Vertraulich**.
4. Tippe auf **Erstellen**, dann auf **Verwalten**. Kopiere die **Client-ID** und erzeuge mit **Neues Geheimnis** das **Client-Secret** (wird nur einmal angezeigt).
5. Trage beides in den Einstellungen unter **Videospiele** ein.

## RAWG (optional) (ca. 5 Min.)

Zweite Quelle für Videospiele.

1. Fordere auf rawg.io/apidocs einen kostenlosen **API Key** an (Konto, kurzes Formular, nicht kommerziell).
2. Füge ihn in den Einstellungen bei **RAWG-Schlüssel** ein.

## TMDB (Filme) (ca. 5 Min.)

DVDs und Blu-rays mit Regie, Jahr, Inhalt und Poster.

1. Lege auf themoviedb.org ein Konto an und bestätige die E-Mail.
2. Öffne den Link **API-Schlüssel beantragen**. Typ: **Developer**, nicht kommerziell, kurze Beschreibung der App.
3. Kopiere den **API-Schlüssel** (nicht den „API Read Access Token“) und füge ihn bei **TMDB** ein.

## Rebrickable (LEGO) (ca. 5 Min.)

LEGO-Sets per Name oder Setnummer, z. B. 75192.

1. Lege auf rebrickable.com ein Konto an.
2. Öffne die API-Seite und kopiere deinen **API-Schlüssel**.
3. Füge ihn bei **Rebrickable** in den Einstellungen ein.

## Comic Vine (Comics) (ca. 5 Min.)

Comic-Hefte mit Ausgabe, Jahr und Cover.

1. Lege auf comicvine.gamespot.com ein Konto an.
2. Öffne die API-Seite und kopiere den **API-Schlüssel**.
3. Füge ihn bei **Comic Vine** in den Einstellungen ein.

## BoardGameGeek (Brettspiele) (ca. 10 Min.)

Brettspiele per Titel, mit Verlag, Spielerzahl und Schachtelbild.

1. Lege auf boardgamegeek.com ein Konto an und bestätige die E-Mail.
2. Öffne **Anwendung registrieren**, trage „Regal“ als private, nicht-kommerzielle Sammlungs-App ein und erzeuge einen **Token**. BoardGameGeek prüft Anträge, das kann dauern.
3. Füge den Token bei **BoardGameGeek** in den Einstellungen ein.

## eBay (Preise) (ca. 20 Min.)

Marktwert und Preisvergleich aus aktuellen Angeboten. Am Mac bequemer.

1. Registriere dich auf developer.ebay.com mit deinem eBay-Konto als Entwickler und akzeptiere die Bedingungen.
2. Öffne **Application Keys** und erzeuge ein **Production**-Schlüsselpaar (nicht Sandbox).
3. Wähle bei der Frage zur Kontolöschung, dass du **keine eBay-Nutzerdaten speicherst** (Ausnahme beantragen). Regal speichert nur Preise.
4. Kopiere **App ID (Client ID)** und **Cert ID (Client Secret)** und trage beides bei **eBay (Preise)** ein.

