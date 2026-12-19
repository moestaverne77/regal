# Eine Mac-App signiert zu GitHub und in den App Store bringen

So läuft es bei Regal. Für eine zweite App gilt derselbe Weg. Die Team-ID `64L64HAPWZ` und das Entwicklerkonto sind dieselben, nur Name, Bundle-ID und Schema ändern sich. Nicht getestet, weil ich hier nicht bauen kann; Schritte stammen aus `tools/release.sh` und `docs/APPSTORE.md`.

## Überblick
| Weg | Zertifikat | Wie |
|---|---|---|
| GitHub (Direktvertrieb) | **Developer ID Application** + Notarisierung | `tools/release.sh` baut, signiert, notarisiert, zippt und legt das GitHub-Release an |
| Mac App Store | **Apple Distribution** (Xcode legt es automatisch an) | Archive in Xcode › Organizer › Upload |
| iOS (falls vorhanden) | Apple Distribution | Archive des iOS-Schemas › Upload |

## Einmalig pro Mac
1. Developer-ID-Zertifikat: Xcode › Settings › Accounts › Team › *Manage Certificates* › **+** › *Developer ID Application*.
2. App-spezifisches Passwort auf account.apple.com erzeugen (Anmeldung und Sicherheit › App-spezifische Passwörter).
3. Notarisierungs-Profil im Schlüsselbund ablegen. Der Profilname steht im Skript (`regal-notary`); für die zweite App kann dasselbe Profil bleiben, es gehört zum Konto, nicht zur App.
```bash
xcrun notarytool store-credentials regal-notary --apple-id DEINE@APPLE-ID --team-id 64L64HAPWZ
```
4. Werkzeuge: `brew install gh xcodegen`, dann `gh auth login`.

## Einmalig pro App
1. **Projekt mit XcodeGen** (`project.yml`): `DEVELOPMENT_TEAM: "64L64HAPWZ"`, `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, Entitlements je Variante.
2. **Zwei Varianten** im Projekt:
   - Direkt: Konfiguration `Release`, Entitlements ohne iCloud-Zwang, eigener Updater erlaubt.
   - App Store: Konfiguration `Release-AppStore` mit Schalter `APPSTORE`, Schema `<App>-AppStore`, automatische Signatur (`Apple Development` im Build, Apple Distribution beim Upload). Keine Spenden-/Update-Funktionen im Store-Build.
3. `tools/release.sh` in das neue Repo kopieren und die Namen anpassen: Schema (`-scheme Regal`), Pfad `build/Build/Products/Release/Regal.app`, ZIP- und Release-Titel.
4. Bei Apple: App-ID mit den nötigen Capabilities (z. B. iCloud) auf developer.apple.com anlegen, in App Store Connect die App anlegen (Name, Bundle-ID, SKU).

## GitHub-Release (jedes Mal)
Vorher alles committen. Das Skript bricht bei ungesicherten Änderungen ab.
```bash
tools/release.sh 1.0.0 "Kurzbeschreibung"
```
Das Skript:
1. prüft `gh`, `xcodegen`, saubere Working Copy und dass die Version noch frei ist,
2. zählt die Build-Nummer hoch und setzt `MARKETING_VERSION` in `project.yml`,
3. baut mit `xcodebuild -configuration Release` und signiert mit *Developer ID Application*, Hardened Runtime und Zeitstempel,
4. prüft mit `codesign --verify --deep --strict`,
5. notarisiert (`xcrun notarytool submit --wait`, meist 1 bis 5 Minuten) und heftet das Ticket an (`stapler staple`),
6. prüft Gatekeeper (`spctl --assess`),
7. zippt die App, committet die Versionsänderung, pusht und legt das GitHub-Release mit dem ZIP an.

Release-Notizen aus einer Datei (fish):
```fish
tools/release.sh 1.0.0 (cat docs/RELEASE_NOTES_1.0.0.md | string collect)
```
Vor jedem Release Xcode-Formatierungsänderungen an `.xcstrings` mit `git restore` verwerfen.

## App Store (jedes Mal)
```bash
xcodegen generate
open <App>.xcodeproj
```
1. Schema **`<App>-AppStore`** wählen, Ziel *Any Mac*.
2. *Product › Archive*.
3. Organizer › **Distribute App › App Store Connect › Upload**. Signiert wird automatisch mit Apple Distribution.
4. In App Store Connect die Version anlegen, den hochgeladenen Build auswählen, Texte, Screenshots, Datenschutz, Altersfreigabe ausfüllen, einreichen.
5. Vor dem ersten Einreichen: CloudKit-Schema von Development nach Production übernehmen (falls iCloud genutzt wird). Version und Build müssen pro Upload eindeutig sein.

## Häufige Stolpersteine
- **CloudKit:** Neue Felder im synchronisierten Modell vor dem Release im CloudKit-Dashboard per *Deploy Schema Changes to Production* übernehmen (Details in `docs/APPSTORE.md`). Sonst Sync-Fehler „Failed to modify some records“.
- „Missing Document Configuration“ beim iOS-Upload: `LSSupportsOpeningDocumentsInPlace` und `CFBundleDocumentTypes` im Info.plist setzen.
- Versionsnummer schon vergeben: Skript bricht ab, höhere Nummer nehmen.
- Geheimnisse (Schlüssel, Tokens) nie in `project.yml`, sondern in eine nicht eingecheckte `Config/Local.xcconfig`.
- Nach Neuanlegen von Dateien oder Änderungen an `project.yml` immer `xcodegen` laufen lassen.
- Der Mac-App-Store-Upload und das GitHub-Release sind getrennte Builds mit getrennten Zertifikaten.
