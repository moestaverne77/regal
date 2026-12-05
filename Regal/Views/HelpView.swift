import AppKit
import SwiftUI

struct HelpTopic: Identifiable, Hashable {
    let title: String
    let symbol: String
    let text: String
    var id: String { title }
}

/// Hilfefenster (Hilfe › Regal Hilfe).
struct HelpView: View {
    @State private var selection: HelpTopic? = HelpView.topics.first

    var body: some View {
        NavigationSplitView {
            List(HelpView.topics, selection: $selection) { topic in
                Label(topic.title, systemImage: topic.symbol).tag(topic)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            if let topic = selection {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(topic.title).font(.largeTitle.bold())
                        Text(LocalizedStringKey(topic.text))
                            .font(.body)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(minWidth: 640, minHeight: 400)
        .background(ScreenFit(minSize: NSSize(width: 640, height: 400)))
    }

    static let topics: [HelpTopic] = [
        HelpTopic(title: "Erste Schritte", symbol: "sparkles", text: "**Willkommen bei Regal!** Hier verwaltest du Bücher, LPs, CDs, DVDs, Blu-rays, Spiele und mehr – wie in einem echten Regal.\n\n1. Klicke oben links auf **Hinzufügen** (⌘N).\n2. Halte den Strichcode (EAN/ISBN) vor die Kamera oder suche nach dem Titel.\n3. Wähle den Treffer, fertig – Cover, Autor und Beschreibung kommen automatisch.\n\nAlles bleibt auf deinem Mac. Optional kannst du über iCloud synchronisieren (Einstellungen)."),
        HelpTopic(title: "Artikel hinzufügen", symbol: "plus.circle", text: "**Einzeln:** ⌘N. Kamera oder Suchfeld, dann den Treffer wählen. „Text lesen“ erkennt den Titel vom Cover, wenn es keinen Strichcode gibt.\n\n**Serien-Scan:** ⇧⌘N. Die Kamera bleibt an, jeder Strichcode wird ohne Rückfrage hinzugefügt. Ideal für ganze Regalbretter.\n\n**Kamera wählen:** In den Scan-Fenstern kannst du die Kamera wechseln. Ein iPhone in der Nähe erscheint als Kamera (Continuity Camera) und liest Strichcodes am besten.\n\n**iPhone-Scanner:** Einstellungen › iPhone-Scanner einschalten und die Begleit-App „Regal Scanner“ verbinden.\n\n**Importieren:** Mehr (…) › Importieren – Backup, Goodreads- oder Discogs-Export (CSV)."),
        HelpTopic(title: "Ansichten", symbol: "square.grid.2x2", text: "Oben rechts schaltest du zwischen **Regal**, **3D-Regal**, **Buchrücken** und **Liste** um.\n\nEin Klick auf ein Buch zieht es aus dem Regal und zeigt es **groß in 3D**. Mit der Maus kannst du es drehen. Mit **← →** blätterst du durch, mit **Esc** oder „Zurückstellen“ stellst du es zurück.\n\n**Informationen** blendet die Detailleiste ein und aus. Hier bearbeitest du Titel, Zustand, Standort, Tags, Notizen und siehst den Wert."),
        HelpTopic(title: "Sortieren und Filtern", symbol: "line.3.horizontal.decrease", text: "In der Seitenleiste filterst du nach Typ (Bücher, LPs …), **Verliehen**, **Ausgeliehen**, **Wunschliste**, **Zu verkaufen** und Tags.\n\n**Eigene Regale:** Seitenleiste › „Neues Regal …“. Du legst Regeln fest, z. B. *Genre enthält Krimi* und *Bewertung größer als 3*. Das Regal füllt sich automatisch.\n\n**Drag & Drop:** Ziehe Artikel auf eine Kategorie oder einen Tag in der Seitenleiste, um sie zu verschieben.\n\n**Mehrfachauswahl:** ⌘-Klick oder ⇧-Klick. Das Kontextmenü (Rechtsklick) wirkt auf alle gewählten Artikel."),
        HelpTopic(title: "Verleihen und Ausleihen", symbol: "person.crop.circle.badge.clock", text: "**Verleihen:** Rechtsklick › Verleihen … Name oder Kontakt wählen, Rückgabedatum festlegen. Am Rückgabetag gibt es eine Erinnerung.\n\n**Verleih-Scan:** Menü „+“ › Verleih-Scan. Name wählen, dann Strichcodes scannen – oder im Modus „Zurücknehmen“ zurückgebrachte Artikel scannen.\n\n**Ausgeliehen:** Beim Hinzufügen „Geliehen“ ankreuzen und eintragen, von wem. Diese Artikel zählen nicht zu deinem Besitz, du bekommst eine Rückgabe-Erinnerung."),
        HelpTopic(title: "Cover und Daten", symbol: "photo", text: "Fehlt ein Cover? Im Informationsbereich auf **Cover suchen …** klicken. Regal sucht in mehreren Quellen.\n\n**Eigenes Bild:** Ziehe ein Bild (aus Finder oder Safari) auf die geöffnete Informationsleiste oder in das Cover-Fenster. Alternativ „Datei wählen …“ oder „Einfügen“ aus der Zwischenablage.\n\n**Spiele:** Mit einem kostenlosen IGDB-Zugang (Einstellungen) findest du Spiele per Titel und Box-Cover für Game Boy, NES, PlayStation, Xbox, Switch und PC. Tippe in der Suche den Titel, gern mit Plattform („Tetris Game Boy“), und stelle den Typ auf „Spiel“. Als zweite Quelle kannst du einen kostenlosen RAWG-Schlüssel eintragen (Einstellungen; Daten von rawg.io). Alte Module haben oft keinen Strichcode – dann ist die Titelsuche der Weg.\n\n**Fehlende Daten nachladen:** Mehr (…) › Fehlende Cover und Daten suchen."),
        HelpTopic(title: "Wert und Preise", symbol: "eurosign.circle", text: "Regal schätzt den Wert über **eBay** (aktuelle Angebote) und bei Schallplatten/CDs über den **Discogs**-Marktplatz.\n\nDafür brauchst du kostenlose Zugangsdaten, die du in den **Einstellungen** einträgst (⌘,). Sie liegen im Schlüsselbund deines Macs.\n\nDie Schätzung ist eine Orientierung, kein Gutachten. Sie basiert auf Angebotspreisen, nicht auf tatsächlich erzielten Verkaufspreisen."),
        HelpTopic(title: "Online-Dienste einrichten", symbol: "key", text: "**Wofür?** Ohne Zugänge funktionieren Strichcode-Scan, Büchersuche und Musik-Suche trotzdem. Mit kostenlosen Zugängen kommen Spiele, Preise und mehr Cover dazu. Alle Werte trägst du in den **Einstellungen** ein (dort stehen auch die Links zur Anmeldung) und sie liegen im Schlüsselbund.\n\n**Discogs (LPs, CDs, Marktplatzpreis):** Konto erstellen, dann Einstellungen › Developers › „Generate new token“.\n\n**eBay (Preise):** Als Entwickler im eBay Developer Program registrieren und die Produktionsschlüssel (App-ID und Cert-ID) kopieren.\n\n**Google-Bildersuche (mehr Cover):** Unter programmablesearchengine.google.com eine Suchmaschine mit Bildersuche anlegen und in der Google Cloud Console einen API-Schlüssel für die „Custom Search API“ erzeugen.\n\n**IGDB (Spiele, auch Game Boy und Co.):** Über Twitch. 1) Auf dev.twitch.tv anmelden (Zwei-Faktor-Anmeldung muss aktiv sein). 2) Konsole › Anwendungen › „Anwendung registrieren“. 3) **Name:** zum Beispiel „Regal Spielesuche“ (muss bei Twitch einmalig sein). 4) **OAuth Redirect URL:** `https://localhost` eintragen und „Hinzufügen“ klicken, sie wird nie benutzt. 5) **Kategorie:** Application Integration. 6) **Client-Typ:** Vertraulich. 7) Erstellen, dann „Verwalten“: **Client-ID** kopieren und „Neues Geheimnis“ erzeugen (**Client-Secret**, wird nur einmal angezeigt). Beides in den Einstellungen unter IGDB eintragen.\n\n**RAWG (zweite Spielequelle):** Kostenlosen Schlüssel auf rawg.io/apidocs holen und eintragen. Nur für nicht-kommerzielle Nutzung."),
        HelpTopic(title: "Backup und Export", symbol: "externaldrive", text: "**Automatisch:** Einstellungen › Backup › Ordner wählen. Regal sichert täglich und behält die letzten 10 Dateien.\n\n**Manuell:** Mehr (…) › Backup (JSON, enthält Cover und Verleih), CSV-Tabelle, **Webseite (HTML)** zum Teilen oder **PDF-Inventar** (z. B. für die Versicherung).\n\n**Wiederherstellen:** Mehr (…) › Importieren und die JSON-Datei wählen."),
        HelpTopic(title: "Tastenkürzel", symbol: "keyboard", text: "⌘N – Hinzufügen\n⇧⌘N – Serien-Scan\n⌘F – Suchen\n⌘, – Einstellungen\n← → – in der großen Ansicht blättern\nEsc – Buch zurückstellen\n⌘-Klick / ⇧-Klick – Mehrfachauswahl\n⌘? – diese Hilfe"),
        HelpTopic(title: "Probleme lösen", symbol: "wrench.and.screwdriver", text: "**Kamera bleibt schwarz:** Systemeinstellungen › Datenschutz & Sicherheit › Kamera › Regal erlauben.\n\n**Nichts gefunden:** Nicht jede EAN ist in den freien Katalogen. Suche per Titel oder lege den Artikel manuell an.\n\n**Kein Preis:** Zugangsdaten für eBay bzw. Discogs fehlen (Einstellungen).\n\n**Die App lässt sich nicht öffnen („nicht verifizierter Entwickler“):** Rechtsklick auf die App › Öffnen › Öffnen. Oder im Terminal: `xattr -dr com.apple.quarantine /Applications/Regal.app`\n\n**Feedback und Fehler:** Hilfe › Feedback senden … bereitet eine Nachricht auf GitHub vor (mit Version und macOS, ohne persönliche Daten). Du siehst sie vor dem Absenden und kannst sie ändern. Dafür brauchst du ein kostenloses GitHub-Konto; alternativ: Hilfe › Fehler melden."),
        HelpTopic(title: "Über Regal", symbol: "heart", text: "Regal ist kostenlos und quelloffen. Wenn es dir gefällt, freue ich mich über einen Kaffee: Hilfe › **Regal unterstützen** (PayPal).\n\n**Updates:** Regal › Nach Updates suchen … Neue Versionen erscheinen als Download auf GitHub. Du musst nichts selbst bauen.\n\n**Datenschutz:** Siehe PRIVACY.md im Projekt. Regal sammelt keine Daten über dich.\n\n**Impressum:** Hilfe › Impressum.")
    ]
}
