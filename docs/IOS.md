# iPhone- und iPad-App (RegalIOS)

Die iOS-App ist ein eigenes Ziel (`RegalIOS`) im selben Projekt, mit eigener, auf das Handy zugeschnittener Oberfläche.
Sie teilt sich Datenmodell, Suchdienste (Google Books, Discogs, BoardGameGeek …), Wertschätzung und Schlüsselbund-Code
mit der Mac-App und synchronisiert über denselben iCloud-Container (`iCloud.de.moestaverne.Regal`).

Enthalten: Regal (Raster/Liste, Suche, Filter, Sortierung), Wunschliste, Verleih mit Erinnerung, Detailansicht mit
Bearbeiten, Strichcode-Scan (Kamera), Titelsuche, Wert aktualisieren oder selbst eintragen, Einstellungen für die Zugänge,
Zusammenführen doppelter Einträge.
Noch nicht enthalten: 3D-Regal, Buchrücken-Ansicht, Etiketten, Versicherungsbericht, Verkaufshilfen, Serien-Scan.

## Bauen
```bash
cd ~/regal/regal && git pull && xcodegen generate && open Regal.xcodeproj
```
In Xcode das Schema **Regal-iOS** und ein iPhone-Simulator oder dein iPhone wählen, dann ▶︎.
Für Kamera und iCloud brauchst du ein echtes Gerät (im Simulator ist beides eingeschränkt).

## In den App Store (universeller Kauf mit der Mac-App)
1. App Store Connect → Regal Sammlungsverwaltung → **Plattform hinzufügen → iOS**.
2. Dieselbe Bundle-ID `de.moestaverne.Regal` verwenden.
3. In Xcode Schema **Regal-iOS**, Ziel „Any iOS Device (arm64)“ → Product → Archive → Distribute App → App Store Connect.
4. Screenshots für iPhone (6,9″) und iPad (13″) hochladen, Texte wie im Mac-Eintrag.

## Synchronisierung
- **Sammlung:** über CloudKit (Mac: Einstellungen › „Über iCloud synchronisieren“, iPhone/iPad: immer an).
- **Zugangsdaten (Tokens):** über den iCloud-Schlüsselbund, Ende-zu-Ende verschlüsselt. Geht das nicht (Mac-Build ohne
  Provisioning-Profil, iCloud-Schlüsselbund aus), bleiben sie nur auf dem Gerät. Der Zustand steht in den Einstellungen.
- **Statusleiste:** unten im Regal (Mac und iOS) zeigt, ob gerade aus iCloud geladen oder an iCloud gesendet wird, wann
  zuletzt synchronisiert wurde und wie viele Artikel lokal liegen. iCloud selbst verrät nicht, wie viele Datensätze noch
  ausstehen; beim ersten Abgleich wächst die Artikelzahl sichtbar.
