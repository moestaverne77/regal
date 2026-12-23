import SwiftData
import SwiftUI

/// Sammelstelle, damit Menüs aus beliebigen Ansichten den Verkaufs-Assistenten oder „Verkauft“ öffnen können.
@MainActor @Observable
final class SellRouter {
    static let shared = SellRouter()
    var listing: Item?
    var sold: Item?
    var bundle: ItemBundle?
    /// Wechselt in die Verkaufssuche; `focus` ist der Artikel, der dort gewählt werden soll.
    var showSell = false
    var focus: PersistentIdentifier?

    func sell(_ items: [Item]) {
        ItemUndo.shared.change(String(localized: "Zum Verkauf markieren"), items) { for i in items { i.forSale = true; i.isWishlist = false } }
        focus = items.count == 1 ? items[0].persistentModelID : nil
        showSell = true
    }
}

/// Mehrere Artikel, die als ein Paket verkauft werden.
struct ItemBundle: Identifiable {
    let id = UUID()
    let items: [Item]
}

/// Artikel als verkauft eintragen: Preis, Datum und Käufer bzw. Plattform. Der Artikel verlässt das Regal und zählt in der Statistik.
struct SoldSheet: View {
    @Bindable var item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var priceText = ""
    @State private var date = Date.now
    @State private var buyer = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CoverView(item: item).frame(width: 40, height: 56)
                VStack(alignment: .leading) {
                    Text(item.isSold ? String(localized: "Verkauf bearbeiten") : String(localized: "Als verkauft eintragen")).font(.headline)
                    Text(item.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            .padding()
            Divider()
            Form {
                TextField("Verkaufspreis in €", text: $priceText)
                DatePicker("Verkauft am", selection: $date, displayedComponents: .date)
                TextField("Käufer oder Plattform (optional)", text: $buyer, prompt: Text("z. B. eBay, Kleinanzeigen"))
                if let paid = item.purchasePrice, let sold = price {
                    LabeledContent("Gewinn / Verlust") {
                        let diff = sold - paid
                        Text(diff.formatted(.currency(code: "EUR").sign(strategy: .always())))
                            .foregroundStyle(diff >= 0 ? Color.green : Color.red)
                    }
                }
                Text("Der Artikel verschwindet aus dem Regal und steht unter „Verkauft“ in der Seitenleiste. Die Einnahme erscheint in der Statistik.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if item.isSold {
                    Button("Zurück ins Regal", role: .destructive) {
                        ItemUndo.shared.change(String(localized: "Zurück ins Regal"), [item]) { item.soldAt = nil; item.soldPrice = nil; item.soldTo = "" }
                        dismiss()
                    }
                }
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Speichern") {
                    ItemUndo.shared.change(String(localized: "Verkauf"), [item]) {
                        item.soldAt = date
                        item.soldPrice = price
                        item.soldTo = buyer.trimmingCharacters(in: .whitespaces)
                        item.forSale = false
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(width: 440)
        .onAppear {
            date = item.soldAt ?? .now
            buyer = item.soldTo
            let p = item.soldPrice ?? item.valueMedian
            priceText = p.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? ""
        }
    }

    private var price: Double? { Double(priceText.replacingOccurrences(of: ",", with: ".")) }
}
