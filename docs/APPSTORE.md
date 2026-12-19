# Regal im Mac App Store

Der Store-Build ist eine eigene Konfiguration (`Release-AppStore`, Schalter `APPSTORE`) und ein eigenes Schema (`Regal-AppStore`).
Der Direktvertrieb über GitHub (`tools/release.sh`) bleibt unverändert.

## Was der Store-Build anders macht
- kein eigener Updater (Updates laufen über den App Store)
- keine Spenden- und Unterstützen-Links, keine Spendenabfrage
- Entitlements mit iCloud/CloudKit (`Regal/Regal-AppStore.entitlements`, Container `iCloud.de.moestaverne.Regal`)
- `PrivacyInfo.xcprivacy` und `ITSAppUsesNonExemptEncryption = NO`

## Einmal bei Apple einrichten
1. developer.apple.com › Identifiers: App-ID `de.moestaverne.Regal` mit iCloud (CloudKit) anlegen; Container `iCloud.de.moestaverne.Regal` anlegen.
2. App Store Connect › Apps › **+** › Neue App (macOS, Bundle-ID wählen, Name, Sprache, SKU).
3. Texte (Deutsch und Englisch), Screenshots (siehe `docs/screenshots`), Kategorie, Altersfreigabe, Datenschutz-URL (z. B. die PRIVACY.md auf GitHub), Support-URL.
4. Prüfhinweis: Regal läuft ohne Zugangsdaten; eBay-, Discogs-, IGDB- und BGG-Schlüssel sind optional.

## Hochladen
```bash
xcodegen generate
open Regal.xcodeproj
```
In Xcode das Schema **Regal-AppStore** wählen, dann *Product › Archive*, im Organizer **Distribute App › App Store Connect › Upload**.
Signiert wird automatisch mit „Apple Distribution“ (Xcode legt die Zertifikate bei Bedarf an).

## Vor dem ersten Einreichen
- CloudKit-Schema im CloudKit-Dashboard von „Development“ nach „Production“ übernehmen.
- Die Quellenangabe für BoardGameGeek („Data provided by BoardGameGeek“) ist Pflicht und muss in der App sichtbar sein.

## CloudKit-Schema bei jedem Update prüfen
Die App aus dem Store nutzt die Production-Umgebung von CloudKit. Dort entstehen Felder nicht automatisch wie in Development.
Fügt eine Version dem synchronisierten Modell (z. B. `Item`) neue Felder hinzu, **vor der Veröffentlichung**:
1. `icloud.developer.apple.com/dashboard` › Container `iCloud.de.moestaverne.Regal` › Umgebung *Development*.
2. **Deploy Schema Changes to Production …**, Änderungen prüfen (nur additiv), **Deploy**.
Ohne das meldet die iCloud-Synchronisierung „Failed to modify some records“ / „Couldn't fetch some items when fetching changes“ (so geschehen bei Version 1.2.x; nach dem Deploy war der Fehler weg).
Einmal deployte Felder lassen sich nicht mehr ändern oder löschen.

