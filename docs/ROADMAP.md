# Regal – Ideen und nächste Schritte

Notizen zur Weiterentwicklung (Stand: Dezember 2026). Noch nichts davon ist umgesetzt.

## 1. Wunschliste mit Preisbeobachtung
**Ziel:** Artikel auf der Wunschliste werden automatisch bei den Plattformen gesucht. Regal meldet, ob und zu welchem Preis es sie gibt, auch wenn die App nicht geöffnet ist.

**Offene Fragen und Ansatz**
- Hintergrundausführung: iOS `BGAppRefreshTask` (unzuverlässig, das System bestimmt den Zeitpunkt); am Mac ein Login-Item oder ein Hintergrundprozess, solange der Mac läuft.
- Zuverlässiger wäre ein kleiner Server, der die Wunschlisten prüft und per Push (APNs) meldet. Das kostet Betrieb und widerspricht dem „alles bleibt auf dem Gerät“-Prinzip (Datenschutz).
- Quellen: eBay (Browse API, vorhanden), Discogs-Marketplace, Kleinanzeigen und momox (rechtlich und technisch prüfen, kein offizielles API).
- Preisgrenze pro Artikel („melde mich ab X €“), Zustand (neu/gebraucht), nur bestimmte Plattformen.
- Benachrichtigungen: lokale Notifications (UNUserNotificationCenter) reichen, wenn der Hintergrundlauf klappt; sonst Server-Push.
- Datenmodell: Item hat schon Wunschlisten-Status? Prüfen; zusätzlich Felder für Zielpreis, letzter Fund, Preisverlauf.

## 2. Teilen mit Freunden und Ausleihanfragen
Ausgearbeitetes Konzept, auch zum Senden per AirDrop: [TEILEN.md](TEILEN.md).
**Ziel:** Freunde sehen meine Bibliothek und fragen Ausleihen an.

**Varianten**
- A: **CloudKit-Sharing** (CKShare): Sammlung oder einzelne Regale freigeben, ohne eigenen Server. SwiftData unterstützt Sharing noch nicht direkt; es bräuchte Core Data oder CloudKit direkt.
- B: **Öffentliche Webseite** (HTML-Export gibt es schon): schreibgeschützter Link, Anfragen per Mail/Nachricht. Einfach, aber keine Anfragen in der App.
- C: Eigener Server mit Konten (Freunde, Anfragen, Status). Mehr Aufwand, mehr Möglichkeiten.
- Ausleihanfrage: Status (angefragt, zugesagt, verliehen, zurück) mit dem vorhandenen Verleih (`Loan`) verknüpfen; Benachrichtigung an den Besitzer.
- Datenschutz: nur freigegebene Regale, Preise und Notizen ausblenden.

## 3. Tausch- und Verkaufsbörse
**Ziel:** eigene Plattform zum Tauschen oder Verkaufen unter Regal-Nutzern.

**Überlegungen**
- Braucht zwingend einen Server (Konten, Angebote, Suche, Nachrichten) und damit Betrieb, Moderation, Meldefunktion, Datenschutzerklärung, Nutzungsbedingungen.
- Apple: Nutzergenerierte Inhalte verlangen Melden, Blockieren, Moderation (Richtlinie 1.2). Zahlungen für physische Waren dürfen außerhalb von In-App-Käufen laufen; Abwicklung selbst (Zahlung, Haftung, Betrug, Steuerrecht/Gewerblichkeit) ist der aufwändige Teil.
- Stufenplan: (1) Angebote nur anzeigen („zu verkaufen / zum Tausch“ im Freundeskreis, auf Basis von Punkt 2); (2) Tauschvorschläge ohne Zahlung; (3) erst danach Zahlungsabwicklung, oder Verweis auf bestehende Plattformen.
- Offene Frage: Lohnt der Betrieb? Vorher Bedarf testen (z. B. mit der Freundes-Funktion).

## 4. 3D-Darstellung verbessern
- **DVD-/Blu-ray-Hüllen detailreicher:** Hüllenform mit Rücken, Falz, Logo-Balken, Reflexion, Rückseite mit Text; Material (Glanz) und Kanten.
- **Mac:** In großer und kleiner Ansicht soll sich das Objekt leicht bewegen (Wippen) wie in der iOS-App. Nachschauen, wie die iOS-Animation umgesetzt ist (SceneKit oder SwiftUI), und die Mac-Ansicht angleichen; in der kleinen Ansicht (Regalzelle) sparsam, damit es flüssig bleibt (Performance).

## 5. Zeitschriften erfassen
**Status: zurückgestellt. Erst bauen, wenn Nutzer danach fragen.** (Notiert am 29.12.2026)

**Anlass:** Zeitschriften-Barcodes werden nicht gefunden. Beispiel `4193942715005` mit Zusatzcode `01` bzw. `02`: `419` = deutscher Pressecode, `39427` = Nummer der Zeitschrift, `1500` = Preis (15,00 €), `5` = Prüfziffer, Zusatzcode = Heftnummer.

**Problem**
- Keine ISBN im Code, kein frei nutzbares Verzeichnis der Zeitschriftennummern bekannt. Probe bei der Deutschen Nationalbibliothek: kein Treffer.
- Alle Hefte haben bei gleichem Preis denselben Hauptcode. Der Serienscan überspringt Heft 2 deshalb als „Schon im Regal“. Den Zusatzcode wertet Regal nicht aus.

**Idee**
1. Pressecode erkennen, „Das ist eine Zeitschrift“ melden, Preis eintragen.
2. Titel und Heftnummer einmal eingeben, Cover fotografieren. Beim nächsten Heft derselben Zeitschriftennummer den Titel vorschlagen.
3. Hefte mit gleichem Code nur bei gleicher Heftnummer als doppelt behandeln.
4. Eigene Kategorie „Zeitschriften“.

**Vor dem Bauen klären:** Liest der Scanner den zweistelligen Zusatzcode mit? Weitere Pressecodes neben `419`. Eine neue Kategorie oder ein neues Feld für die Heftnummer betrifft auch iCloud-Abgleich, Export und Freigabe.

**Bis dahin:** von Hand anlegen (z. B. unter „Sonstiges“), Heftnummer in den Titel, Cover fotografieren.
