# Apps-Seite (moestaverne.eu/apps)

Statische Seite, erzeugt aus `build.py`. Keine Datenbank, keine Cookies, keine externen Dienste.

```bash
python3 website/build.py            # erzeugt website/dist für den Ordner /apps
python3 website/build.py --base ""  # für den Test auf der Hauptebene eines Servers
python3 website/build.py --upload   # baut und lädt per FTPS hoch
python3 website/build.py --ftp-setup  # Zugangsdaten neu eingeben, dann hochladen
```

Beim ersten `--upload` fragt das Skript nach Server, Benutzer, Passwort und Ordner. Das Passwort liegt danach im Schlüsselbund,
der Rest in `~/.config/moestaverne-apps/ftp.json`. Nichts davon gehört ins Repository. Hochgeladen wird nur verschlüsselt (FTPS).
Ein selbst ausgestelltes Zertifikat des Hosters merkt sich das Skript beim Einrichten. Ändert es sich, bricht es ab.
Gelöscht wird auf dem Server nie etwas, und in einen Ordner mit WordPress lädt das Skript nichts.

Anpassen: Texte, Status („wird bald veröffentlicht“ = Button ohne `url`) und Links stehen oben in `build.py` (Liste `APPS`).
Sobald eine App im Store ist: `url` eintragen, `kind="primary"`, neu bauen, hochladen.
Texte weiterer Apps können in `website/apps.json` stehen (überschreibt die Felder gleichen Namens).
Icons: `assets-src/<app>/icon.png` (256×256) ablegen, dann wird es automatisch genutzt (Nucleon: `Assets/AppIcon.png`, SD-Flasher: `Icon/icon_1024.png` aus deren Repos).

## Stand (25.12.2026)
- Online unter `moestaverne.eu/apps/`: Startseite, Regal, Nucleon, SD-Flasher, Datenschutz.
- Neu gebaut, noch hochzuladen: SpaceGlance 1.5.0.
- Neues aus Regal 1.3.1 und 1.4 ist absichtlich versteckt. Wenn 1.4.0 im Store ist: `python3 website/build.py --regal-140` und `dist/` neu hochladen.
- Offen: Icons von Nucleon und SD-Flasher nach `assets-src/<app>/icon.png`, Store-Links.
- Wenn Regal 1.4 auch für den Mac erscheint: „der Mac folgt“ streichen und Auswahlrahmen, Menübefehle und Widerrufen ergänzen.
