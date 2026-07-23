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

    receipt.total            // 17,20 €
    receipt.total.formatted()
    receipt.lines.map(\.total.cents)
}
#endif
