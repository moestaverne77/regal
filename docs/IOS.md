# iPhone- und iPad-App (RegalIOS)

Die iOS-App ist ein eigenes Ziel (`RegalIOS`) im selben Projekt, mit eigener, auf das Handy zugeschnittener Oberfläche.
Sie teilt sich Datenmodell, Suchdienste (Google Books, Discogs, BoardGameGeek …), Wertschätzung und Schlüsselbund-Code
mit der Mac-App und synchronisiert über denselben iCloud-Container (`iCloud.de.moestaverne.Regal`).

Enthalten: Seitenleiste (iPad) bzw. Startliste (iPhone) mit allen Ansichten wie am Mac – Typen, Status, Lesen/Nutzung,
Reihen (mit Lücken), eigene intelligente Regale, Tags, Wertvoll/Ohne Preis, Statistik, Empfehlungen, Papierkorb und
„Bei eBay online“ (Stand vom Mac); Raster, Liste oder Buchrücken-Regal mit Suche, Typ-Filter, Sortierung und
Mehrfachauswahl; Detailansicht mit Bearbeiten; Cover suchen, fotografieren, aus Fotos wählen; Verleih mit Erinnerung und
Verleih-Scan; Strichcode-Scan (auch mehrere nacheinander), Titelsuche, manuell; Wert aktualisieren; Verkauft-Workflow und
Inserat vorbereiten; Versicherungs-PDF, Etiketten, Export mit Vorlage, CSV und JSON-Backup; Trinkgeld; Einstellungen.
Noch nicht enthalten: 3D-Regal, Foto-Erkennung, Webseiten-Import, direktes Einstellen bei eBay/Discogs.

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
4. Screenshots für iPhone (6,9″, 1320×2868) und iPad (13″, 2064×2752) hochladen, Texte wie im Mac-Eintrag (`docs/STORE_TEXTE.md`).
5. Vorher das CloudKit-Schema von Development nach Production deployen (Deploy Schema Changes …), sonst fehlen neuen Felder
   in der Store-Version.

## Synchronisierung
- **Sammlung:** über CloudKit (Mac: Einstellungen › „Über iCloud synchronisieren“, iPhone/iPad: immer an).
- **Zugangsdaten (Tokens):** über den iCloud-Schlüsselbund, Ende-zu-Ende verschlüsselt. Geht das nicht (Mac-Build ohne
  Provisioning-Profil, iCloud-Schlüsselbund aus), bleiben sie nur auf dem Gerät. Der Zustand steht in den Einstellungen.
- **Statusleiste:** unten im Regal (Mac und iOS) zeigt, ob gerade aus iCloud geladen oder an iCloud gesendet wird, wann
  zuletzt synchronisiert wurde und wie viele Artikel lokal liegen. iCloud selbst verrät nicht, wie viele Datensätze noch
  ausstehen; beim ersten Abgleich wächst die Artikelzahl sichtbar.
