#if canImport(Playgrounds)
import Playgrounds
import EMHardwareKit

// Esplorazione dal vivo nel canvas di Xcode 26 (non è un test: non asserisce nulla,
// non gira in CI). Compilato via solo dove il modulo Playgrounds esiste.
#Playground {
    let receipt = FiscalReceipt(
        lines: [
            .init(description: "Margherita", quantity: 2, unitPrice: Money(cents: 800), department: 1),
            .init(description: "Caffe", quantity: 1, unitPrice: Money(cents: 120), department: 2),
        ],
        payments: [.init(method: .contanti, amount: Money(cents: 1720))])

    // Il target eredita `.treatAllWarnings(as: .error)`: un'espressione buttata
    // via non passa piu'. I valori si legano a un nome, che nel canvas si ispeziona
    // uguale.
    let totale = receipt.total                      // 17,20 €
    let totaleFormattato = receipt.total.formatted()
    let centesimiPerRiga = receipt.lines.map(\.total.cents)
    _ = (totale, totaleFormattato, centesimiPerRiga)
}
#endif
