public import EMInventory
import SwiftUI
import EMDesignSystem

/// La lista della spesa: i prodotti sotto soglia, con quanto manca per tornarci.
/// Si genera da sé (è una vista sul database), non si compila a mano.
struct ListaSpesaView: View {
    let model: InventoryModel

    var body: some View {
        List(model.shopping) { item in
            HStack {
                Text(item.name).font(.headline)
                Spacer()
                Text("manca \(quantita(item.manca)) \(item.unit)")
                    .monospacedDigit()
                    .foregroundStyle(EMPalette.accento(.attesa))
            }
            .emTapTarget(.riga, allargaInLarghezza: true)
        }
        .overlay {
            if model.shopping.isEmpty {
                ContentUnavailableView("Niente da comprare", systemImage: "cart")
            }
        }
    }
}

/// Le quantità di magazzino sono frazionarie (0,4 kg): due decimali, senza zeri inutili.
func quantita(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)))
}
