import SwiftUI

/// Hinweis auf den Mehrwert der Mac-App: gleicher Kauf (universeller Kauf), gleiche Sammlung über iCloud.
struct MacBenefitsView: View {
    @Environment(\.dismiss) private var dismiss
    var embedded = false

    private struct Benefit: Identifiable {
        let id = UUID(); let symbol: String; let color: Color; let title: LocalizedStringKey; let text: LocalizedStringKey
    }
    private let benefits: [Benefit] = [
        Benefit(symbol: "eurosign.circle.fill", color: .green, title: "Preise automatisch abrufen",
                text: "momox, rebuy, medimops, Booklooker, ZVAB und Discogs: Regal holt für deine ganze Sammlung Ankaufs- und Marktpreise. Auf dem iPhone siehst du sie danach bei jedem Artikel."),
        Benefit(symbol: "cart.fill", color: .blue, title: "Direkt verkaufen",
                text: "Inserate bei eBay und Discogs einstellen, mehrere Artikel als Paket anbieten, Angebote beenden und Verkäufe automatisch eintragen."),
        Benefit(symbol: "list.bullet.rectangle.fill", color: .orange, title: "Ankauf-Liste",
                text: "Die Preise aller Ankäufer nebeneinander. Der beste ist grün markiert, die Strichcodes lassen sich kopieren."),
        Benefit(symbol: "tablecells.fill", color: .purple, title: "Liste mit Spalten und Filtern",
                text: "Alle Spalten ein- und ausblenden, nach Preisen sortieren und mit Filtern wie „>2“ oder „2-9“ durchsuchen."),
        Benefit(symbol: "cube.fill", color: .pink, title: "3D-Regal und Großansicht",
                text: "Dein Regal als 3D-Szene, Bücher in der Großansicht drehen und betrachten."),
        Benefit(symbol: "checklist", color: .teal, title: "Einrichtungsassistent",
                text: "Führt Schritt für Schritt durch alle Zugänge, sortiert nach Aufwand."),
    ]

    private let shots: [(String, LocalizedStringKey)] = [
        ("MacShot3D", "Das Regal mit Großansicht und allen Angaben zum Buch"),
        ("MacShotTable", "Liste mit Preisspalten von momox, rebuy, medimops, Booklooker, ZVAB und Discogs"),
        ("MacShotSell", "Verkaufssuche mit Preisen, Discogs-Inserat und Verkaufsplattformen"),
        ("MacShotEbay", "Bei eBay online: alle Angebote und Pakete im Blick"),
        ("MacShotStats", "Statistik mit Wert im Zeitverlauf"),
    ]

    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }

    private var content: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "laptopcomputer.and.iphone").font(.system(size: 40)).foregroundStyle(.white)
                        Text("Mehr mit Regal für den Mac").font(.title.bold()).foregroundStyle(.white)
                        Text("Dein Regal ist über iCloud schon auf dem Mac. Dort kann Regal noch deutlich mehr für dich erledigen. Es ist derselbe Kauf, du zahlst nichts extra.")
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))

                    ForEach(benefits) { b in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: b.symbol).font(.title3).foregroundStyle(.white)
                                .frame(width: 42, height: 42).background(b.color.gradient, in: RoundedRectangle(cornerRadius: 11))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.title).font(.headline)
                                Text(b.text).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(shots, id: \.0) { name, caption in
                            VStack(alignment: .leading, spacing: 6) {
                                Image(name).resizable().scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                                Text(caption).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    Text("So bekommst du es: Suche auf deinem Mac im Mac App Store nach „Regal“ (Regal Sammlungsverwaltung) und lade die App mit derselben Apple-ID. Deine Sammlung erscheint dort automatisch.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20)
            }
        }
        .navigationTitle("Regal für den Mac")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !embedded { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } } }
    }
}

/// Der erste Eintrag der Sammlung (nur in „Alle Artikel“): bleibt, bis der Nutzer ihn entfernt. Kein Datensatz, wird also nicht synchronisiert.
struct WelcomeRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "laptopcomputer.and.iphone").font(.title2).foregroundStyle(.white)
                .frame(width: 44, height: 60)
                .background(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text("Willkommen: Regal für den Mac").lineLimit(2)
                Text("Tipps und Bilder · wischen zum Entfernen").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct WelcomeCell: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "laptopcomputer.and.iphone").font(.system(size: 44)).foregroundStyle(.white)
                .frame(width: 100, height: 140)
                .background(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 6))
                .frame(height: 150, alignment: .bottom)
            Text("Willkommen: Regal für den Mac").font(.caption).lineLimit(2).multilineTextAlignment(.center)
            Text("Tipps und Bilder").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Seite, in die der Willkommens-Eintrag führt.
struct WelcomeDetail: View {
    var body: some View { MacBenefitsView(embedded: true) }
}

/// Kleine Karte für Listen: öffnet die Übersicht der Mac-Vorteile.
struct MacBenefitsCard: View {
    var dismissible = false
    @AppStorage("macPromoHidden") private var hidden = false
    @State private var show = false

    var body: some View {
        if !(dismissible && hidden) {
            Button { show = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "laptopcomputer.and.iphone").font(.title2).foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mehr mit Regal für den Mac").font(.headline).foregroundStyle(.primary)
                        Text("Preise abrufen, bei eBay und Discogs verkaufen und mehr. Im selben Kauf enthalten.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .swipeActions(edge: .trailing) {
                if dismissible { Button("Ausblenden") { hidden = true }.tint(.gray) }
            }
            .sheet(isPresented: $show) { MacBenefitsView() }
        }
    }
}
