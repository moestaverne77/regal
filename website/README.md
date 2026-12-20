# Apps-Seite (moestaverne.eu/apps)

Statische Seite, erzeugt aus `build.py`. Keine Datenbank, keine Cookies, keine externen Dienste.

```bash
python3 website/build.py            # erzeugt website/dist für den Ordner /apps
python3 website/build.py --base ""  # für den Test auf der Hauptebene eines Servers
cd website && zip -r apps-site.zip dist
```

Den **Inhalt von `dist/`** per FTP nach `…/apps/` hochladen (neben WordPress, ohne dessen Dateien zu ändern).

Anpassen: Texte, Status („wird bald veröffentlicht“ = Button ohne `url`) und Links stehen oben in `build.py` (Liste `APPS`).
Sobald eine App im Store ist: `url` eintragen, `kind="primary"`, neu bauen, hochladen.
Texte weiterer Apps können in `website/apps.json` stehen (überschreibt die Felder gleichen Namens).
Icons: `assets-src/<app>/icon.png` (256×256) ablegen, dann wird es automatisch genutzt (Nucleon: `Assets/AppIcon.png`, SD-Flasher: `Icon/icon_1024.png` aus deren Repos).
