import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

/// Il conto sospeso si registra battendo il documento con l'importo **non
/// riscosso**: la vendita risulta il giorno del pasto, e l'incasso di giorni
/// dopo non è una seconda vendita.
@Suite("Conto sospeso")
struct SuspendedBillTests {
    private func bill(cents: Int, covers: Int = 0, coperto: Int = 0) -> Bill {
        Bill(lines: [OrderLine(id: UUID(), orderId: UUID(), menuItemId: UUID(),
                               itemName: "Bruschetta", unitPriceCents: cents,
                               department: "cucina", vatRate: 10, quantity: 1,
                               variants: [], note: nil, course: 1,
                               status: .servita, createdAt: Date())],
             covers: covers, coverChargeCents: coperto, discountCents: 0)
    }

    private func pagamento(_ cents: Int, _ metodo: PaymentMethodDB = .contanti) -> Payment {
        Payment(id: UUID(), orderId: UUID(), method: metodo, amountCents: cents,
                posReference: nil, fiscalDocument: nil, customerId: nil,
                staffId: nil, createdAt: Date())
    }

    @Test("Il documento di un sospeso porta l'importo come non riscosso")
    func unpaidBecomesNonRiscosso() throws {
        let receipt = try buildFiscalReceipt(bill: bill(cents: 1000), payments: [],
                                         unpaid: Money(cents: 1000))
        #expect(receipt.payments.count == 1)
        #expect(receipt.payments.first?.method == .nonRiscosso)
        #expect(receipt.payments.first?.amount == Money(cents: 1000))
        // La vendita e' quella: cambia come e' stata (non) pagata, non quanto vale.
        #expect(receipt.total == Money(cents: 1000))
    }

    @Test("Un acconto e il resto in sospeso stanno sullo stesso documento")
    func partialPaymentPlusUnpaid() throws {
        let receipt = try buildFiscalReceipt(bill: bill(cents: 1000),
                                         payments: [pagamento(400)],
                                         unpaid: Money(cents: 600))
        #expect(receipt.payments.map(\.method) == [.contanti, .nonRiscosso])
        // I pagamenti devono pareggiare il totale, o la RT rifiuta il documento.
        #expect(receipt.payments.reduce(Money.zero) { $0 + $1.amount } == receipt.total)
    }

    @Test("Il coperto entra nel sospeso come in ogni altro conto")
    func coverChargeIsPartOfTheSuspendedAmount() throws {
        let conto = bill(cents: 1000, covers: 2, coperto: 250)
        let receipt = try buildFiscalReceipt(bill: conto, payments: [],
                                         unpaid: conto.total)
        #expect(conto.total == Money(cents: 1500))
        #expect(receipt.payments.first?.amount == Money(cents: 1500))
        #expect(receipt.total == Money(cents: 1500))
    }

    @Test("Senza sospeso il documento è identico a prima")
    func noUnpaidChangesNothing() throws {
        let receipt = try buildFiscalReceipt(bill: bill(cents: 1000),
                                         payments: [pagamento(1000)])
        #expect(receipt.payments.map(\.method) == [.contanti])
    }

    @Test("Un importo sospeso nullo o negativo non aggiunge righe di pagamento")
    func zeroUnpaidAddsNothing() throws {
        let receipt = try buildFiscalReceipt(bill: bill(cents: 1000),
                                         payments: [pagamento(1000)],
                                         unpaid: .zero)
        #expect(receipt.payments.count == 1)
        let sovrapagato = try buildFiscalReceipt(bill: bill(cents: 1000),
                                             payments: [pagamento(1200)],
                                             unpaid: Money(cents: -200))
        #expect(sovrapagato.payments.count == 1)
    }
}
