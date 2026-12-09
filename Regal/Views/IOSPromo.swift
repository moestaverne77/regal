import SwiftUI

/// Hinweis auf Regal für iPhone und iPad: gleicher Kauf, gleiche Sammlung über iCloud.
struct IOSPromoSheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct Benefit: Identifiable {
        let id = UUID(); let symbol: String; let color: Color; let title: LocalizedStringKey; let text: LocalizedStringKey
    }
    private let benefits: [Benefit] = [
        Benefit(symbol: "barcode.viewfinder", color: .blue, title: "Scannen mit der iPhone-Kamera",
                text: "Strichcodes von Büchern, Platten, DVDs und Spielen scannen, auch viele nacheinander. Die Artikel landen sofort in deiner Sammlung."),
        Benefit(symbol: "icloud.fill", color: .cyan, title: "Deine Sammlung immer dabei",
                text: "Über iCloud ist dein Regal auf Mac, iPhone und iPad gleich. Im Laden siehst du, ob du ein Buch oder eine Platte schon hast."),
        Benefit(symbol: "person.crop.circle.badge.clock", color: .orange, title: "Verleih mit Erinnerung",
                text: "Verleihen und zurücknehmen per Scan, mit Erinnerung, wenn etwas überfällig ist."),
        Benefit(symbol: "eurosign.circle.fill", color: .green, title: "Preise und Verkäufe unterwegs",
                text: "Die am Mac abgerufenen Ankaufs- und Marktpreise siehst du bei jedem Artikel. Inserat vorbereiten und „Verkauft“ eintragen geht auch vom Sofa aus."),
        Benefit(symbol: "ipad.and.iphone", color: .purple, title: "Für iPhone und iPad",
                text: "Auf dem iPad mit Seitenleiste wie am Mac, auf dem iPhone als übersichtliche Startliste."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "ipad.and.iphone").font(.system(size: 40)).foregroundStyle(.white)
                        Text("Regal für iPhone und iPad").font(.title.bold()).foregroundStyle(.white)
                        Text("Dein Regal gibt es auch für unterwegs. Es ist derselbe Kauf, du zahlst nichts extra, und deine Sammlung erscheint dort automatisch.")
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))

                    ForEach(benefits) { b in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: b.symbol).font(.title3).foregroundStyle(.white)
                                .frame(width: 42, height: 42).background(b.color.gradient, in: RoundedRectangle(cornerRadius: 11))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.title).font(.headline)
                                Text(b.text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Text("So bekommst du es: Suche auf dem iPhone oder iPad im App Store nach „Regal“ (Regal Sammlungsverwaltung) und lade die App mit derselben Apple-ID. Aktiviere auf dem Mac in den Einstellungen die iCloud-Synchronisierung.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(24)
            }
            Divider()
            HStack { Spacer(); Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction) }.padding(12)
        }
        .frame(width: 560, height: 640)
    }
}

/// Karte am Anfang von „Alle Artikel“, bis sie ausgeblendet wird.
struct IOSPromoCard: View {
    @AppStorage("iosPromoHidden") private var hidden = false
    @State private var show = false

    var body: some View {
        if !hidden {
            HStack(spacing: 14) {
                Image(systemName: "ipad.and.iphone").font(.title2).foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Willkommen: Regal für iPhone und iPad").font(.headline)
                    Text("Scannen, Sammlung und Preise unterwegs. Im selben Kauf enthalten.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Mehr erfahren") { show = true }
                Button("Ausblenden", systemImage: "xmark") { hidden = true }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .help("Hinweis ausblenden (unter Mehr wieder aufrufbar)")
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .windowBackgroundColor)))
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08)))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .sheet(isPresented: $show) { IOSPromoSheet() }
        }
    }
}
