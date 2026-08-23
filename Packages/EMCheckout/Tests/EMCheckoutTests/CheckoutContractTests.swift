import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

@Suite("Contratti cassa")
struct CheckoutContractTests {
    @Test("I pagamenti del documento fiscale pareggiano il totale")
    func receiptPaymentsEqualReceiptTotal() throws {
        let bill = CheckoutFixtures.bill(
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, quantity: 2)],
            covers: 2,
            coverChargeCents: 250
        )
        let receipt = try buildBalancedFiscalReceipt(
            bill: bill,
            payments: [
                CheckoutFixtures.payment(cents: 1000, method: .contanti),
                CheckoutFixtures.payment(cents: 1100, method: .pos),
            ]
        )
        let paid = receipt.payments.reduce(Money.zero) { $0 + $1.amount }

        #expect(paid == receipt.total)
        #expect(receipt.total == bill.total)
    }

    @Test("Il totale del conto non perde mai il coperto")
    func billTotalIncludesCoverCharge() {
        let bill = CheckoutFixtures.bill(
            lines: [
                CheckoutFixtures.orderLine("A", cents: 1000, quantity: 1),
                CheckoutFixtures.orderLine("B", cents: 550, quantity: 2),
            ],
            covers: 3,
            coverChargeCents: 250
        )

        #expect(bill.coverCharge == Money(cents: 750))
        #expect(bill.total == Money(cents: 2850))
    }

    @Test("Gli split sommano esattamente l'importo sorgente")
    func splitSumsExactlyToSourceAmount() {
        let amount = Money(cents: 1000)
        let parts = splitEqually(amount, ways: 3)

        #expect(parts == [Money(cents: 334), Money(cents: 333), Money(cents: 333)])
        #expect(parts.reduce(Money.zero, +) == amount)
    }

    @Test("Un conto sospeso mette il residuo come non riscosso")
    func suspendedReceiptUsesNonRiscosso() throws {
        let bill = CheckoutFixtures.bill(
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, quantity: 1)],
            covers: 1,
            coverChargeCents: 250
        )
        let receipt = try buildBalancedFiscalReceipt(
            bill: bill,
            payments: [CheckoutFixtures.payment(cents: 500, method: .contanti)],
            unpaid: Money(cents: 550)
        )

        #expect(receipt.payments.contains(FiscalReceipt.Payment(method: .nonRiscosso, amount: Money(cents: 550))))
    }

    @Test("Il saldo di un sospeso non viene registrato come seconda vendita")
    func settledSuspendedBillUsesSaldoSospeso() {
        #expect(settlementFiscalDocumentKind(isSuspended: false) == .scontrino)
        #expect(settlementFiscalDocumentKind(isSuspended: true) == .saldoSospeso)
    }

    @Test("La sessione espone uno snapshot immutabile del conto")
    func checkoutSessionSnapshotKeepsReadOnlyStateTogether() {
        let bill = CheckoutFixtures.bill(
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, quantity: 1)],
            covers: 1,
            coverChargeCents: 250
        )
        let payments = [CheckoutFixtures.payment(cents: 500, method: .contanti)]
        let session = CheckoutSession(
            bill: bill,
            payments: payments,
            customer: nil,
            outstanding: outstanding(total: bill.total, payments: payments),
            isSuspended: true
        )

        #expect(session.bill == bill)
        #expect(session.payments == payments)
        #expect(session.outstanding == Money(cents: 550))
        #expect(session.isSuspended)
    }
}
