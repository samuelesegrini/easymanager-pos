import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

@Suite("Sconto sul documento fiscale")
@MainActor
struct CheckoutFiscalDiscountTests {
    /// 30,00 € di cucina al 10% e 10,00 € di bar al 22%: uno sconto di 4,00 €
    /// deve abbattere 3,00 € della base al 10% e 1,00 € di quella al 22%.
    private func contoMisto(scontoCents: Int) -> Bill {
        Bill(
            lines: [
                CheckoutFixtures.orderLine("Risotto", cents: 1_500, quantity: 2, vatRate: 10.00),
                CheckoutFixtures.orderLine("Vino", cents: 1_000, quantity: 1, vatRate: 22.00),
            ],
            covers: 0,
            coverChargeCents: 0,
            discountCents: scontoCents
        )
    }

    @Test("Lo sconto si ripartisce fra i reparti in proporzione all'imponibile")
    func discountSplitsAcrossDepartmentsProRata() throws {
        let receipt = try buildFiscalReceipt(bill: contoMisto(scontoCents: 400), payments: [])
        let scontoPerReparto = Dictionary(
            grouping: receipt.lines.filter { $0.unitPrice < .zero },
            by: \.department
        ).mapValues { $0.reduce(Money.zero) { addMoney($0, $1.total) } }

        // Reparto 2 = IVA 10%, reparto 3 = IVA 22% (profilo italianRestaurant).
        #expect(scontoPerReparto[2] == Money(cents: -300))
        #expect(scontoPerReparto[3] == Money(cents: -100))
    }

    /// La proprietà che tiene in piedi l'emissione: il totale del documento è il
    /// dovuto, quindi i pagamenti lo pareggiano e la RT accetta lo scontrino.
    @Test("Il documento scontato pareggia e si lascia battere")
    func discountedReceiptBalances() throws {
        let bill = contoMisto(scontoCents: 400)
        #expect(bill.grossTotal == Money(cents: 4_000))
        #expect(bill.total == Money(cents: 3_600))

        let pagamento = Payment(
            id: UUID(), orderId: UUID(), method: .contanti, amountCents: 3_600,
            posReference: nil, fiscalDocument: nil, customerId: nil, staffId: nil,
            createdAt: Date(timeIntervalSince1970: 1)
        )
        let receipt = try buildBalancedFiscalReceipt(bill: bill, payments: [pagamento])
        #expect(receipt.total == Money(cents: 3_600), "il totale battuto è il dovuto scontato")
    }

    /// Con arrotondamenti sfavorevoli la somma delle quote deve comunque tornare:
    /// un centesimo perso qui è un'emissione che fallisce a conto già incassato.
    @Test("Anche con arrotondamenti scomodi il documento pareggia")
    func awkwardRoundingStillBalances() throws {
        for sconto in 1...200 {
            let bill = Bill(
                lines: [
                    CheckoutFixtures.orderLine("A", cents: 333, quantity: 1, vatRate: 10.00),
                    CheckoutFixtures.orderLine("B", cents: 333, quantity: 1, vatRate: 22.00),
                    CheckoutFixtures.orderLine("C", cents: 334, quantity: 1, vatRate: 4.00),
                ],
                covers: 0, coverChargeCents: 0, discountCents: sconto
            )
            let receipt = try buildFiscalReceipt(bill: bill, payments: [])
            #expect(receipt.total == bill.total, "sconto \(sconto): documento \(receipt.total.cents), dovuto \(bill.total.cents)")
        }
    }

    @Test("Lo sconto entra anche nel coperto, che è imponibile come le righe")
    func discountAlsoReducesTheCoverCharge() throws {
        let bill = Bill(
            lines: [CheckoutFixtures.orderLine("Pizza", cents: 800, quantity: 1, vatRate: 10.00)],
            covers: 2, coverChargeCents: 100, discountCents: 500
        )
        // 8,00 + 2,00 di coperto = 10,00 imponibile, tutto al 10% -> stesso reparto.
        #expect(bill.grossTotal == Money(cents: 1_000))
        #expect(bill.total == Money(cents: 500))
        #expect(try buildFiscalReceipt(bill: bill, payments: []).total == Money(cents: 500))
    }

    @Test("Senza sconto il documento non cambia di una riga")
    func withoutDiscountTheReceiptIsUnchanged() throws {
        let receipt = try buildFiscalReceipt(bill: contoMisto(scontoCents: 0), payments: [])
        #expect(receipt.lines.allSatisfy { $0.unitPrice > .zero })
        #expect(receipt.total == Money(cents: 4_000))
    }

    @Test("Uno sconto oltre il conto azzera il dovuto, non lo fa negativo")
    func discountBeyondTheBillFloorsAtZero() throws {
        let bill = contoMisto(scontoCents: 999_999)
        #expect(bill.total == .zero)
        #expect(try buildFiscalReceipt(bill: bill, payments: []).total == .zero)
    }

    @Test("Uno sconto negativo è un errore strutturale del conto")
    func negativeDiscountIsAValidationError() {
        let bill = Bill(lines: [], covers: 0, coverChargeCents: 0, discountCents: -1)
        #expect(bill.validationErrors.contains(.negativeDiscountCents(-1)))
    }
}
