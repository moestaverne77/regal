import SwiftUI

/// Ein Schritt der Einrichtung: Dauer, Nutzen, Anleitung und woran Regal erkennt, dass er erledigt ist.
struct IOSSetupStep: Identifiable {
    let id: String
    let symbol: String
    let color: Color
    let minutes: Int
    /// Schlüsselbund-Einträge; sind alle gefüllt, gilt der Schritt als erledigt.
    let keys: [String]
    let title: String
    let benefit: String
    let steps: [String]
    let links: [(String, URL)]

    /// Startseite des Dienstes (zum Anlegen des Kontos), zusätzlich zum Link auf die API-Seite.
    var home: URL? { Self.homes[id] }
    private static let homes: [String: URL] = [
        "discogs": URL(string: "https://www.discogs.com")!,
        "igdb": URL(string: "https://www.twitch.tv")!,
        "rawg": URL(string: "https://rawg.io")!,
        "tmdb": URL(string: "https://www.themoviedb.org")!,
        "rebrickable": URL(string: "https://rebrickable.com")!,
        "comicvine": URL(string: "https://comicvine.gamespot.com")!,
        "bgg": URL(string: "https://boardgamegeek.com")!,
        "ebay": URL(string: "https://developer.ebay.com")!]

    var detected: Bool { keys.allSatisfy { !(Keychain.get($0) ?? "").isEmpty } }

    static let all: [IOSSetupStep] = [
        IOSSetupStep(id: "discogs", symbol: "opticaldisc.fill", color: .purple, minutes: 5, keys: ["discogsToken"],
            title: String(localized: "Discogs-Token"),
            benefit: String(localized: "Platten und CDs finden, mit Cover und Marktplatzpreis."),
            steps: [
            String(localized: "Lege auf discogs.com ein kostenloses Konto an und bestätige die E-Mail."),
            String(localized: "Tippe auf **Token erzeugen** und melde dich an."),
            String(localized: "Tippe auf **Generate new token** und kopiere den langen Text (halten, dann **Kopieren**)."),
            String(localized: "Wechsle zurück zu Regal und füge ihn in den Einstellungen bei **Discogs** ein.")],
            links: [(String(localized: "Token erzeugen"), URL(string: "https://www.discogs.com/settings/developers")!)]),
        IOSSetupStep(id: "igdb", symbol: "gamecontroller.fill", color: .pink, minutes: 10, keys: ["twitchClientID", "twitchClientSecret"],
            title: String(localized: "Videospiele (IGDB)"),
            benefit: String(localized: "Spiele von Game Boy bis PlayStation per Titel, mit Cover."),
            steps: [
            String(localized: "Lege auf twitch.tv ein Konto an und aktiviere die **Zwei-Faktor-Anmeldung** (Einstellungen › Sicherheit und Datenschutz). Twitch verlangt das für Entwickler."),
            String(localized: "Öffne die Twitch-Konsole und tippe auf **Anwendung registrieren**."),
            String(localized: "Name z. B. „Regal Spielesuche“. OAuth Redirect URL: `https://localhost`. Kategorie: Application Integration. Client-Typ: **Vertraulich**."),
            String(localized: "Tippe auf **Erstellen**, dann auf **Verwalten**. Kopiere die **Client-ID** und erzeuge mit **Neues Geheimnis** das **Client-Secret** (wird nur einmal angezeigt)."),
            String(localized: "Trage beides in den Einstellungen unter **Videospiele** ein.")],
            links: [(String(localized: "Twitch-Konsole"), URL(string: "https://dev.twitch.tv/console/apps")!)]),
        IOSSetupStep(id: "rawg", symbol: "dpad.fill", color: .pink, minutes: 5, keys: ["rawgKey"],
            title: String(localized: "RAWG (optional)"),
            benefit: String(localized: "Zweite Quelle für Videospiele."),
            steps: [
            String(localized: "Fordere auf rawg.io/apidocs einen kostenlosen **API Key** an (Konto, kurzes Formular, nicht kommerziell)."),
            String(localized: "Füge ihn in den Einstellungen bei **RAWG-Schlüssel** ein.")],
            links: [(String(localized: "rawg.io/apidocs"), URL(string: "https://rawg.io/apidocs")!)]),
        IOSSetupStep(id: "tmdb", symbol: "film.fill", color: .red, minutes: 5, keys: ["tmdbKey"],
            title: String(localized: "TMDB (Filme)"),
            benefit: String(localized: "DVDs und Blu-rays mit Regie, Jahr, Inhalt und Poster."),
            steps: [
            String(localized: "Lege auf themoviedb.org ein Konto an und bestätige die E-Mail."),
            String(localized: "Öffne den Link **API-Schlüssel beantragen**. Typ: **Developer**, nicht kommerziell, kurze Beschreibung der App."),
            String(localized: "Kopiere den **API-Schlüssel** (nicht den „API Read Access Token“) und füge ihn bei **TMDB** ein.")],
            links: [(String(localized: "API-Schlüssel beantragen"), URL(string: "https://www.themoviedb.org/settings/api")!)]),
        IOSSetupStep(id: "rebrickable", symbol: "square.grid.3x3.fill", color: .orange, minutes: 5, keys: ["rebrickableKey"],
            title: String(localized: "Rebrickable (LEGO)"),
            benefit: String(localized: "LEGO-Sets per Name oder Setnummer, z. B. 75192."),
            steps: [
            String(localized: "Lege auf rebrickable.com ein Konto an."),
            String(localized: "Öffne die API-Seite und kopiere deinen **API-Schlüssel**."),
            String(localized: "Füge ihn bei **Rebrickable** in den Einstellungen ein.")],
            links: [(String(localized: "API-Seite"), URL(string: "https://rebrickable.com/api/")!)]),
        IOSSetupStep(id: "comicvine", symbol: "books.vertical.fill", color: .teal, minutes: 5, keys: ["comicVineKey"],
            title: String(localized: "Comic Vine (Comics)"),
            benefit: String(localized: "Comic-Hefte mit Ausgabe, Jahr und Cover."),
            steps: [
            String(localized: "Lege auf comicvine.gamespot.com ein Konto an."),
            String(localized: "Öffne die API-Seite und kopiere den **API-Schlüssel**."),
            String(localized: "Füge ihn bei **Comic Vine** in den Einstellungen ein.")],
            links: [(String(localized: "API-Seite"), URL(string: "https://comicvine.gamespot.com/api/")!)]),
        IOSSetupStep(id: "bgg", symbol: "dice.fill", color: .green, minutes: 10, keys: ["bggToken"],
            title: String(localized: "BoardGameGeek (Brettspiele)"),
            benefit: String(localized: "Brettspiele per Titel, mit Verlag, Spielerzahl und Schachtelbild."),
            steps: [
            String(localized: "Lege auf boardgamegeek.com ein Konto an und bestätige die E-Mail."),
            String(localized: "Öffne **Anwendung registrieren**, trage „Regal“ als private, nicht-kommerzielle Sammlungs-App ein und erzeuge einen **Token**. BoardGameGeek prüft Anträge, das kann dauern."),
            String(localized: "Füge den Token bei **BoardGameGeek** in den Einstellungen ein.")],
            links: [(String(localized: "Anwendung registrieren"), URL(string: "https://boardgamegeek.com/applications")!)]),
        IOSSetupStep(id: "ebay", symbol: "eurosign.circle.fill", color: .blue, minutes: 20, keys: ["ebayClientID", "ebayClientSecret"],
            title: String(localized: "eBay (Preise)"),
            benefit: String(localized: "Marktwert und Preisvergleich aus aktuellen Angeboten. Am Mac bequemer."),
            steps: [
            String(localized: "Registriere dich auf developer.ebay.com mit deinem eBay-Konto als Entwickler und akzeptiere die Bedingungen."),
            String(localized: "Öffne **Application Keys** und erzeuge ein **Production**-Schlüsselpaar (nicht Sandbox)."),
            String(localized: "Wähle bei der Frage zur Kontolöschung, dass du **keine eBay-Nutzerdaten speicherst** (Ausnahme beantragen). Regal speichert nur Preise."),
            String(localized: "Kopiere **App ID (Client ID)** und **Cert ID (Client Secret)** und trage beides bei **eBay (Preise)** ein.")],
            links: [(String(localized: "Application Keys"), URL(string: "https://developer.ebay.com/my/keys")!)])
    ]
}

/// Gesamtstand der Einrichtung (für den Knopf in der Seitenleiste).
enum IOSSetupProgress {
    static func finished(manualRaw: String) -> Int {
        let manual = Set(manualRaw.split(separator: ",").map(String.init))
        return IOSSetupStep.all.filter { manual.contains($0.id) || $0.detected }.count
    }
    /// Rot bis 40 %, Orange bis 80 %, danach Grün.
    static func color(_ f: Double) -> Color { f >= 0.8 ? .green : (f >= 0.4 ? .orange : .red) }
}

/// Einrichtungsassistent (Einstellungen › Einrichtungsassistent): alle Zugänge, sortiert nach Aufwand.
struct SetupAssistantIOS: View {
    @AppStorage("setupManualDone") private var manualRaw = ""
    @State private var expanded: Set<String> = []
    @State private var tick = 0
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss

    private var manual: Set<String> { Set(manualRaw.split(separator: ",").map(String.init)) }
    private func isDone(_ s: IOSSetupStep) -> Bool { _ = tick; return manual.contains(s.id) || s.detected }
    private func setManual(_ s: IOSSetupStep, _ on: Bool) {
        var m = manual
        if on { m.insert(s.id) } else { m.remove(s.id) }
        manualRaw = m.sorted().joined(separator: ",")
    }
    private var open: [IOSSetupStep] { IOSSetupStep.all.filter { !isDone($0) }.sorted { $0.minutes < $1.minutes } }
    private var done: [IOSSetupStep] { IOSSetupStep.all.filter { isDone($0) } }
    private var remaining: Int { open.reduce(0) { $0 + $1.minutes } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if open.isEmpty {
                    Label("Alles eingerichtet. Viel Freude mit Regal!", systemImage: "party.popper.fill")
                        .font(.headline).foregroundStyle(.green)
                } else {
                    Text("Als Nächstes").font(.title3.bold())
                    Text("Sortiert nach Aufwand. Alles ist freiwillig und jederzeit nachholbar.").font(.callout).foregroundStyle(.secondary)
                    ForEach(Array(open.enumerated()), id: \.element.id) { n, s in card(s, done: false, highlight: n == 0) }
                }
                if !done.isEmpty {
                    Text("Erledigt").font(.title3.bold()).padding(.top, 6)
                    ForEach(done) { card($0, done: true, highlight: false) }
                }
                Text("Deine Zugangsdaten liegen im Schlüsselbund und gehen nur an den jeweiligen Dienst. Regal läuft auch ohne jede Einrichtung. Tipp: Am Mac geht das Einrichten bequemer, die Zugangsdaten kommen dann per iCloud-Schlüsselbund oder Backup aufs iPhone.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("Einrichtungsassistent")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: phase) { _, _ in tick += 1 }
        .onAppear { tick += 1; if let f = open.first { expanded.insert(f.id) } }
    }

    private var header: some View {
        let total = IOSSetupStep.all.count, finished = done.count
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 8)
                Circle().trim(from: 0, to: total == 0 ? 0 : CGFloat(finished) / CGFloat(total))
                    .stroke(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(finished)").font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("von \(total)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 80, height: 80)
            VStack(alignment: .leading, spacing: 4) {
                Text("Hol das Beste aus Regal heraus. Hier siehst du, was noch fehlt, wie lange es dauert und was es bringt.")
                    .font(.callout).foregroundStyle(.secondary)
                if remaining > 0 {
                    Label("Noch etwa \(remaining) Minuten für alles", systemImage: "clock").font(.callout.weight(.medium)).foregroundStyle(.blue)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [.blue.opacity(0.14), .purple.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)))
    }

    private func card(_ step: IOSSetupStep, done: Bool, highlight: Bool) -> some View {
        let isOpen = expanded.contains(step.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { if isOpen { expanded.remove(step.id) } else { expanded.insert(step.id) } }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(done ? Color.green.gradient : step.color.gradient).frame(width: 40, height: 40)
                        Image(systemName: done ? "checkmark" : step.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.headline).foregroundStyle(.primary)
                        Text(step.benefit).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        if !done {
                            Text("ca. \(step.minutes) Min.").font(.caption.weight(.medium)).foregroundStyle(highlight ? .blue : .secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                Divider().padding(.vertical, 10)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(step.steps.enumerated()), id: \.offset) { n, text in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(n + 1)").font(.caption.bold()).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(step.color.gradient))
                            Text(LocalizedStringKey(text)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                    HStack(spacing: 10) {
                        if let home = step.home {
                            Link(destination: home) { Label("Startseite: \((home.host() ?? "").replacingOccurrences(of: "www.", with: ""))", systemImage: "house") }.buttonStyle(.bordered)
                        }
                        ForEach(Array(step.links.enumerated()), id: \.offset) { _, l in
                            Link(destination: l.1) { Label(l.0, systemImage: "arrow.up.right.square") }.buttonStyle(.bordered)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Text("Trage den Schlüssel danach hier ein: Einstellungen › Zugänge und Dienste.").font(.caption).foregroundStyle(.secondary)
                    if step.detected {
                        Label("Regal hat die Einrichtung erkannt.", systemImage: "checkmark.circle").font(.callout).foregroundStyle(.green)
                    } else {
                        Toggle("Als erledigt markieren", isOn: Binding(get: { manual.contains(step.id) }, set: { setManual(step, $0) })).font(.callout)
                    }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(highlight ? Color.blue.opacity(0.08) : Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(highlight ? Color.blue.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: highlight ? 1.5 : 1))
        .opacity(done ? 0.75 : 1)
    }
}


/// Auffällige Karte oben in der Liste und in den Einstellungen: zeigt den Stand und führt in den Einrichtungsassistenten.
struct SetupBanner: View {
    @AppStorage("setupManualDone") private var manualRaw = ""
    @Environment(\.scenePhase) private var phase
    @State private var tick = 0

    static func isComplete(manualRaw: String) -> Bool { IOSSetupProgress.finished(manualRaw: manualRaw) >= IOSSetupStep.all.count }

    var body: some View {
        let total = IOSSetupStep.all.count
        let done = { _ = tick; return IOSSetupProgress.finished(manualRaw: manualRaw) }()
        let f = total == 0 ? 1 : Double(done) / Double(total)
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(f)).stroke(IOSSetupProgress.color(f), style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: "checklist").font(.system(size: 17, weight: .semibold)).foregroundStyle(IOSSetupProgress.color(f))
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text("Einrichtungsassistent").font(.headline).foregroundStyle(.primary)
                Text("Schalte kostenlose Dienste für Spiele, Filme, LEGO und mehr frei. \(done) von \(total) erledigt.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .onChange(of: phase) { _, _ in tick += 1 }
        .onAppear { tick += 1 }
        .accessibilityElement(children: .combine)
    }
}
