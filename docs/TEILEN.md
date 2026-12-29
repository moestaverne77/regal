# Teilen – Konzept

Stand: 25.12.2026. Der Stand der Umsetzung steht am Ende. Zwei Stufen, die unabhängig voneinander sind:

1. **Artikel senden** (AirDrop, Nachrichten, Mail): einmalige Kopie, klein.
2. **Regal freigeben** (iCloud): Freunde sehen die Sammlung laufend und fragen Ausleihen an, groß.

## Stufe 1: Artikel per AirDrop senden

### Ablauf
- Einen oder mehrere Artikel markieren, dann **Senden …** (Kontextmenü, Menü „Artikel“, iOS-Mehrfachauswahl).
- Das System-Teilenfenster erscheint; AirDrop, Nachrichten und Mail gehen damit ohne eigenen Code je Weg.
- Beim Empfänger öffnet sich Regal mit einer Vorschau: Cover, Titel, „schon vorhanden“ bei Dubletten.
- Auswahl: **Auf die Wunschliste** (Vorgabe), **In mein Regal** oder **Abbrechen**. Nichts wird ungefragt übernommen.

### Datei
- Eigener Dateityp `de.moestaverne.Regal.items`, Endung `.regalitems`, Inhalt JSON mit Versionsnummer.
- **Dabei:** Titel, Typ, Autor/Interpret, Verlag/Label, Genre, Jahr, Strichcode, Sprache, Titelliste, Reihe, Beschreibung, Cover (verkleinert).
- **Nie dabei:** Preise, Wert, Standort, Notizen, Tags, Verleih, Verkaufsdaten, Zugangsschlüssel.
- Das Backup-Format wird dafür **nicht** verwendet, weil es genau diese privaten Angaben enthält.

### Technik
- Gemeinsame Datei `Regal/Services/SharedItems.swift` (schreiben, lesen, Dubletten erkennen).
- Dateityp in beiden Info.plists anmelden (`project.yml`).
- Teilen: `ShareLink` bzw. am Mac `NSSharingServicePicker`.
- Öffnen: `onOpenURL` (iOS gibt es das schon für Backups, der Mac braucht es neu).
- Kein Server, keine neuen Berechtigungen, funktioniert auch in der GitHub-Version.

### Grenzen
- Der Empfänger braucht Regal in einer Version, die den Dateityp kennt.
- Viele Artikel mit Covern ergeben große Dateien; für AirDrop unkritisch, für Mail eher nicht.

## Stufe 2: Regal über iCloud freigeben

### Ablauf
- Besitzer wählt **Freigeben …**: die ganze Sammlung oder einzelne (auch eigene) Regale, und lädt Personen ein.
- Freund öffnet den Einladungslink in Regal und sieht unter „Freunde“ eine Ansicht zum Stöbern und Suchen.
- Freund tippt **Ausleihen anfragen** (mit kurzer Nachricht).
- Besitzer bekommt die Anfrage, sagt zu oder ab. Zusage legt einen Verleih (`Loan`) an.

### Aufbau
- Die eigene Datenbank (SwiftData) bleibt unverändert. SwiftData kann selbst keine Freigaben.
- Regal schreibt eine **Kopie** der freigegebenen Artikel direkt mit CloudKit in eine eigene Zone und gibt diese per `CKShare` frei.
- Die Kopie enthält dieselben Felder wie Stufe 1, dazu „gerade verliehen“ ohne Namen.
- Abgleich: nach Änderungen und beim App-Start nur die geänderten Artikel.
- Annahme der Einladung: `CKSharingSupported` und die Rückrufe in Mac- und iOS-App.

### Die eine Entscheidung mit Haken
Eine Anfrage zu schreiben braucht Schreibrecht in der Freigabe.

| Variante | Folge |
|---|---|
| **Eine Freigabe für alle** (Vorschlag) | einfach; Freunde derselben Freigabe könnten die Anfragen der anderen sehen |
| Eine Freigabe je Person | Anfragen bleiben getrennt; die Kopie liegt mehrfach vor, mehr Abgleich |
| Nur lesen, Anfrage per Nachricht | am einfachsten und sichersten; keine Zusage in der App |

Vorschlag: mit **Nur lesen und Anfrage per Nachricht** beginnen, Anfragen in der App erst danach.

### Voraussetzungen und Grenzen
- Alle brauchen iCloud und ein Apple-Gerät mit Regal. Kein Android.
- Nur die Store-Versionen: die GitHub-Version für den Mac hat keine iCloud-Berechtigung.
- Die Kopie zählt zum iCloud-Speicher des Besitzers.
- Vor der Veröffentlichung muss das CloudKit-Schema nach „Production“ übertragen werden.
- `PRIVACY.md` und die Datenschutzangaben im Store müssen ergänzt werden.
- Testen geht nur mit zwei Apple-Konten.

## Reihenfolge

| Schritt | Inhalt | Version (Vorschlag) |
|---|---|---|
| 1 | Artikel senden (Stufe 1) | 1.4 |
| 2 | Freigabe zum Ansehen, Anfrage per Nachricht | 1.5 |
| 3 | Anfragen in der App, Verbindung zum Verleih | später, wenn Schritt 2 genutzt wird |

## Umgesetzt für 1.4.0
- Stufe 1 und Schritt 2 der Tabelle sind gebaut, aber noch nicht übersetzt oder getestet.
- **Senden:** `Regal/Services/SharedItems.swift`. Bewertung und Kurzkritik werden nie mitgeschickt (statt „auf Wunsch“).
- **Freigabe:** `Regal/Services/FriendShare.swift`, Zone `RegalFreunde`, Datensatztyp `SharedItem` (Felder `payload`, `fingerprint`, `cover`). Eine Freigabe, Umfang wählbar: alles, nach Typ oder eigene Regale.
- **Oberfläche:** `Regal/Views/SharingViews.swift`.
- **Name für Freunde:** steht seit 1.4.1 im Titel der Freigabe („Moritz – Regal“), weil iCloud den Namen des Besitzers nicht zuverlässig liefert. Kein eigenes Feld, also kein neues Schema.
- Nur das Gerät, auf dem die Freigabe eingerichtet wurde, überträgt Änderungen: beim Öffnen der App, höchstens alle zehn Minuten, oder von Hand.
- Der Zustand eines Artikels ist für Freunde nicht sichtbar.

## Vor der Veröffentlichung
1. Mit einem Debug-Build eine Freigabe einrichten; dabei entsteht das Schema in der Umgebung „Development“.
2. In der CloudKit Console beim Container `iCloud.de.moestaverne.Regal` **Deploy Schema Changes** ausführen. Sonst scheitert das Freigeben in TestFlight und Store.
3. Mit einem zweiten Apple-Konto den Einladungslink öffnen, einmal bei laufender und einmal bei beendeter App.
4. Freigabe beenden und prüfen, dass das Regal beim Freund verschwindet.
