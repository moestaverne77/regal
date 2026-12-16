# Bugreport-Dienst für Regal

Die App sendet Fehlerberichte (Beschreibung, letzte 5 Schritte, Einstellungen, Fensterbild) an einen kleinen Cloudflare-Worker.
Der Worker legt daraus ein GitHub-Issue an. Das GitHub-Token liegt nur im Worker, nicht in der App.
Bis der Dienst eingerichtet ist, öffnet die App stattdessen das GitHub-Formular (Bild in der Zwischenablage).

## Einrichten (einmalig, ca. 10 Minuten)
1. **Privates Repository** `regal-bugreports` auf GitHub anlegen (dort landen Issues und Screenshots; privat, weil Bilder die Sammlung zeigen können). Dort einmal eine leere Datei `README.md` committen, damit `main` existiert.
2. **Token**: GitHub › Settings › Developer settings › Fine-grained tokens › nur dieses Repository, Rechte *Issues: Read and write* und *Contents: Read and write*.
3. **Worker**: dash.cloudflare.com › Workers & Pages › Create › Hello World-Worker, Inhalt von `worker.js` einfügen, deployen.
4. Unter *Settings › Variables and Secrets*: `GITHUB_TOKEN` (Secret), `REPO` = `moestaverne77/regal-bugreports`, `OWNER` = `moestaverne77`, `APP_KEY` = ein zufälliger Text, optional `NTFY_TOPIC` (siehe unten).
5. In `project.yml` bei **beiden** Zielen (Regal und RegalIOS) eintragen:
   ```yaml
   RegalBugReportURL: "https://<dein-worker>.workers.dev"
   RegalBugReportKey: "<APP_KEY>"
   ```
   Dann `xcodegen` und neu bauen.

## Benachrichtigung
- GitHub schickt dir eine Mail (der Worker erwähnt dich im Issue). In der GitHub-App auf dem iPhone kommt zusätzlich ein Push, wenn Benachrichtigungen an sind.
- Optional: `NTFY_TOPIC` auf einen schwer erratbaren Namen setzen und in der kostenlosen App *ntfy* dasselbe Thema abonnieren.

## Datenschutz
Gesendet wird nur, was der Nutzer im Bericht vorher sieht und angehakt lässt. Nie dabei: Zugangsdaten, Titel der Sammlung, Texteingaben.
Der `APP_KEY` steckt in der App und ist daher kein echtes Geheimnis; er bremst nur Zufallsaufrufe. Gegen Missbrauch hilft zusätzlich eine Rate-Limiting-Regel in Cloudflare.
