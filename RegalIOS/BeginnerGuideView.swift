import SwiftUI

struct GuideSection: Identifiable {
    let symbol: String
    let color: Color
    let title: String
    let text: String
    var id: String { symbol }
}

/// Kurze Einführung in die Bereiche der App; liegt als Eintrag in „Alle Artikel“.
struct BeginnerGuideView: View {
    static let sections: [GuideSection] = [
    GuideSection(symbol: "books.vertical.fill", color: .blue, title: String(localized: "Dein Regal"), text: String(localized: "In der Seitenleiste (Zurück-Pfeil links oben) wählst du, was du siehst: **Alle Artikel** oder einzelne Sorten wie Bücher, LPs, CDs, DVDs, Spiele und Brettspiele. Über das Symbol oben rechts änderst du Typ, Sortierung und **Darstellung**: Raster, 3D-Regal, Regal mit Buchrücken oder Liste. Mit **Liste anpassen** blendest du Bereiche aus, die du nicht brauchst.")),
    GuideSection(symbol: "plus.circle.fill", color: .green, title: String(localized: "Artikel hinzufügen"), text: String(localized: "Tippe oben rechts auf **+**. **Strichcode scannen** erkennt EAN und ISBN, **Mehrere Strichcodes scannen** füllt das Regal in einem Rutsch. **Karte fotografieren** liest den Namen einer Sammelkarte, **Platte fotografieren** erkennt LPs und CDs an Cover und Rückseite. Mit **Titel suchen** findest du Artikel per Namen, **Von Hand eintragen** geht immer. Wähle in der Trefferliste den passenden Eintrag und tippe auf **Hinzufügen**.")),
    GuideSection(symbol: "info.circle.fill", color: .orange, title: String(localized: "Ein Artikel im Detail"), text: String(localized: "Tippe einen Artikel an: Du siehst Cover, Angaben, Notizen und Preise und kannst Felder ändern. Bei Büchern, Platten und Filmen gibt es eine 3D-Ansicht zum Drehen. Über das Menü verleihst du Artikel, setzt sie auf die Wunschliste oder markierst sie als zu verkaufen.")),
    GuideSection(symbol: "person.2.fill", color: .purple, title: String(localized: "Verleihen und Wunschliste"), text: String(localized: "Unter **Status** in der Seitenleiste findest du **Verliehen**, **Ausgeliehen**, **Wunschliste**, **Zum Verkauf** und **Verkauft**. So behältst du im Blick, wer was hat, was du noch haben willst und was weg ist.")),
    GuideSection(symbol: "magnifyingglass", color: .teal, title: String(localized: "Suchen und Ordnen"), text: String(localized: "Das Suchfeld unten durchsucht deine ganze Sammlung. Mit **Auswählen** bearbeitest du mehrere Artikel auf einmal. **Smarte Regale** sammeln Artikel nach Regeln, **Tags** und **Serien** gruppieren, was zusammengehört.")),
    GuideSection(symbol: "icloud.fill", color: .cyan, title: String(localized: "iCloud und Backup"), text: String(localized: "Mit iCloud ist deine Sammlung auf iPhone, iPad und Mac gleich. Den Stand siehst du unten in der Seitenleiste. Unter **Einstellungen › Backup und Wiederherstellung** sicherst du alles als Datei, auf Wunsch mit Kennwort, und spielst sie wieder ein, auch von einem Mac per AirDrop.")),
    GuideSection(symbol: "key.fill", color: .red, title: String(localized: "Mehr Dienste freischalten"), text: String(localized: "Regal funktioniert sofort ohne Anmeldung. Für Spiele, Filme, LEGO, Comics oder Preise schaltest du kostenlose Zugänge frei. Der **Einrichtungsassistent** führt dich Schritt für Schritt, sortiert nach Aufwand. Du erreichst ihn über den Knopf **Einrichtung** oben links in der Seitenleiste.")),
    GuideSection(symbol: "ladybug.fill", color: .gray, title: String(localized: "Hilfe und Fehler"), text: String(localized: "Etwas klappt nicht? **Einstellungen › Fehler melden** schickt dir mit einem Tipp eine Nachricht an den Entwickler, auf Wunsch mit Bildschirmfoto. Du siehst vorher, was gesendet wird. Wenn dir Regal gefällt, freue ich mich über einen Kaffee über **Regal unterstützen**."))
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "book.fill").font(.system(size: 40)).foregroundStyle(.white)
                    Text("Einstieg: So funktioniert Regal").font(.title.bold()).foregroundStyle(.white)
                    Text("Ein kurzer Rundgang durch die Bereiche der App. Alles ist freiwillig, du kannst jederzeit loslegen.")
                        .foregroundStyle(.white.opacity(0.92))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))

                ForEach(Self.sections) { s in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: s.symbol).font(.title3).foregroundStyle(.white)
                            .frame(width: 42, height: 42).background(s.color.gradient, in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.title).font(.headline)
                            Text(LocalizedStringKey(s.text)).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                NavigationLink { SetupAssistantIOS() } label: {
                    Label("Einrichtungsassistent öffnen", systemImage: "checklist").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(20)
        }
        .navigationTitle("Einstieg")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GuideRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "book.fill").font(.title2).foregroundStyle(.white)
                .frame(width: 44, height: 60)
                .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text("Einstieg: So funktioniert Regal").lineLimit(2)
                Text("Kurzer Rundgang · wischen zum Entfernen").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct GuideCell: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "book.fill").font(.system(size: 44)).foregroundStyle(.white)
                .frame(width: 100, height: 140)
                .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 6))
                .frame(height: 150, alignment: .bottom)
            Text("Einstieg: So funktioniert Regal").font(.caption).lineLimit(2).multilineTextAlignment(.center)
            Text("Kurzer Rundgang").font(.caption2).foregroundStyle(.secondary)
        }
    }
}
