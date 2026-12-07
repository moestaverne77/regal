import SwiftUI

/// Artikel als verkauft eintragen: Preis, Datum und Käufer. Der Artikel verlässt das Regal und zählt in der Statistik.
struct IOSSoldSheet: View {
    @Bindable var item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var priceText = ""
    @State private var date = Date.now
    @State private var buyer = ""

    private var price: Double? { Double(priceText.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(item.title).font(.headline)
                }
                Section {
                    TextField("Verkaufspreis in €", text: $priceText).keyboardType(.decimalPad)
                    DatePicker("Verkauft am", selection: $date, displayedComponents: .date)
                    TextField("Käufer oder Plattform (optional)", text: $buyer, prompt: Text("z. B. eBay, Kleinanzeigen"))
                    if let paid = item.purchasePrice, let sold = price {
                        let diff = sold - paid
                        LabeledContent("Gewinn / Verlust") {
                            Text(diff.formatted(.currency(code: "EUR").sign(strategy: .always())))
                                .foregroundStyle(diff >= 0 ? Color.green : Color.red)
                        }
                    }
                } footer: {
                    Text("Der Artikel verschwindet aus dem Regal und steht unter „Verkauft“. Die Einnahme erscheint in der Statistik.")
                }
                if item.isSold {
                    Section {
                        Button("Zurück ins Regal", role: .destructive) {
                            item.soldAt = nil; item.soldPrice = nil; item.soldTo = ""
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(item.isSold ? String(localized: "Verkauf bearbeiten") : String(localized: "Als verkauft eintragen"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        item.soldAt = date
                        item.soldPrice = price
                        item.soldTo = buyer.trimmingCharacters(in: .whitespaces)
                        item.forSale = false
                        dismiss()
                    }
                }
            }
            .onAppear {
                date = item.soldAt ?? .now
                buyer = item.soldTo
                let p = item.soldPrice ?? item.valueMedian
                priceText = p.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? ""
            }
        }
    }
}
