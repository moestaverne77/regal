# Regal

Virtuelles Regal für Bücher, LPs, CDs, DVDs, Blu-rays und mehr (SwiftUI, SwiftData, macOS 26+).
Gestaltung nach den „macOS Golden Gate“-Regeln (kein App-in-der-App, keine verschachtelten Karten,
Glas nur in Systemleisten und schwebenden Steuerelementen).

> **⬇️ [Regal herunterladen (neueste Version)](https://github.com/moestaverne77/regal/releases/latest)** – fertige App für den Mac, nichts muss selbst gebaut werden.

![Regal – Bücher, Spiele und mehr im Überblick](docs/screenshots/shelf-grid.png)

| 3D-Regal mit Schallplatten | Große 3D-Ansicht mit Informationen |
|---|---|
| ![3D-Regal](docs/screenshots/shelf-3d.png) | ![Große Buchansicht](docs/screenshots/book-viewer.png) |

| Tabelle mit Spaltensuche und Sortierung | Verkaufssuche mit Preisvergleich |
|---|---|
| ![Tabelle](docs/screenshots/table-filters.png) | ![Verkaufssuche](docs/screenshots/sell-search.png) |

| Buchrücken-Ansicht | Bei eBay online mit Aufrufen |
|---|---|
| ![Buchrücken](docs/screenshots/spines.png) | ![Bei eBay online](docs/screenshots/ebay-online.png) |

| Statistik |
|---|
| ![Statistik](docs/screenshots/statistics.png) |

*Die Cover gehören den jeweiligen Rechteinhabern und dienen hier nur zur Veranschaulichung.*

## Herunterladen und aktualisieren

Fertige Versionen findest du unter [**Releases**](https://github.com/moestaverne77/regal/releases/latest) (ZIP entpacken, nach *Programme* ziehen). Beim ersten Start:
Rechtsklick › Öffnen, da die App noch nicht von Apple notarisiert ist. Updates meldet die App selbst
(*Regal › Nach Updates suchen …*); sie öffnen den Download – nichts muss gebaut werden.
Hilfe gibt es in der App unter *Hilfe › Regal Hilfe*, Fehler meldest du über *Hilfe › Fehler melden …*.
Datenschutz: siehe [PRIVACY.md](PRIVACY.md). [Impressum](IMPRESSUM.md).

## Unterstützen

Regal ist kostenlos. Wenn es dir gefällt, spendiere gern einen Kaffee über
[PayPal](https://paypal.me/moestaverne) – in der App unter *Hilfe › Regal unterstützen* und
unten in der Seitenleiste.

## Starten

```bash
brew install xcodegen
xcodegen generate
open Regal.xcodeproj
```

In Xcode unter *Signing & Capabilities* ein Team wählen, dann ⌘R.

## Zugänge einrichten

Regal läuft ohne Anmeldung. Für Spiele, Brettspiele, Preise und mehr Cover gibt es kostenlose Zugänge:
[Schritt-für-Schritt-Anleitung für jeden Dienst](docs/ZUGAENGE.md) (steht auch in der App unter *Hilfe*).

## Datenquellen

| Zweck | Quelle | Schlüssel nötig |
|---|---|---|
| Bücher (ISBN/Titel) | Google Books, Open Library | nein |
| CD/LP (EAN/Titel) | Discogs (bevorzugt), MusicBrainz + Cover Art Archive (Fallback) | Discogs-Token, optional |
| DVD/Blu-ray/Sonstiges | UPCitemdb (Testschnittstelle, limitiert) | nein |
| Marktwert | eBay Browse API (aktive Angebote) | ja, in den Einstellungen |

## Funktionen

Kamera-Scan (mit Schnell-Scan), Suche, Duplikat-Warnung, Wunschliste, Verleih mit Rückgabe-Erinnerung
und Nachricht an den Kontakt, Zustand/Kaufpreis/Standort/Tags, Lese- und Hörstatus mit Bewertung,
intelligente Sammlungen, Preis-Verlauf und Statistik, Verkaufstext, JSON-Backup, CSV-Export und -Import
(auch Goodreads und Discogs), Spotlight, Siri/Kurzbefehle („Was habe ich in Regal verliehen“).

## iCloud-Sync (optional)

1. In Xcode: Target *Regal* › *Signing & Capabilities* › *+ Capability* › **iCloud** › *CloudKit* ankreuzen und einen Container anlegen.
2. In der App: Einstellungen › „Über iCloud synchronisieren“ aktivieren, App neu starten.

Ohne diese Schritte läuft die App rein lokal. Der Sync ist bewusst nicht in `project.yml` aktiviert,
weil der Build sonst ohne bezahltes Entwicklerkonto scheitert.

## Weitere Funktionen

- **Kamera wählen** (Serien-/Verleih-Scan): auch ein iPhone über „Continuity Camera“ erscheint als Kamera.
- **Verleih-Scan**: Name wählen, Bücher nacheinander scannen – oder zurückgegebene Artikel scannen.
- **Eigene Regale**: Seitenleiste › Eigene Regale › „Neues Regal …“ mit Regeln (Genre, Wert, Bewertung …).
- **Ausgeliehen**: Bücher, die du dir von anderen geliehen hast, mit Rückgabe-Erinnerung.
- **Backup** in einen Ordner deiner Wahl (täglich), Export als **Webseite (HTML)** und **PDF-Inventar**.
- **Reihen und Bände** mit Hinweis auf fehlende Bände, **Sortierung nach Nachname**, Lese-/Spielstatus mit Datum und Kurzkritik.
- **Export-Vorlagen** (Webseite, Tabelle, Markdown, eigene Vorlagen mit Platzhaltern), **Etiketten und Regalschilder** (QR-Code oder Strichcode) und ein **Versicherungs-Inventar** als PDF.
- **Empfehlungen** aus Lieblingsautoren/-interpreten und Genres.
- **iPhone-Scanner**: Ziel `RegalScanner` (iOS 17) – Strichcodes per Kamera des iPhones, Kopplung über sechsstelligen Code.
- **Eigenes Cover**: Bild auf die geöffnete Informationsleiste (oder den Cover-Dialog) ziehen.

## Sprachen

Regal gibt es auf Deutsch und Englisch. Beim Start gilt die Systemsprache des Macs (Deutsch, sonst Englisch). Unter Einstellungen › Sprache lässt sie sich festlegen; die Änderung gilt nach einem Neustart. Die Texte stehen in `Regal/Localizable.xcstrings` (String Catalog, Schlüssel sind die deutschen Texte). Dafür braucht `xcodegen` eine aktuelle Version.

## Lizenz

[MIT](LICENSE). Die in den Screenshots gezeigten Cover gehören den jeweiligen Rechteinhabern und sind nicht Teil der Lizenz.
