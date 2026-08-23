import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

private func line(_ name: String, cents: Int, qty: Int, vat: Double = 10.00) -> OrderLine {
    OrderLine(id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: name,
              unitPriceCents: cents, department: "cucina", vatRate: vat, quantity: qty,
              variants: [], note: nil, course: 1, status: .inviata, createdAt: Date())
}

@Suite("Coperto")
struct CoverChargeTests {
    @Test("Il coperto è coperti × tariffa e si somma al totale")
    func addsToTotal() {
        let bill = Bill(lines: [line("A", cents: 1000, qty: 2)], covers: 4, coverChargeCents: 250, discountCents: 0)
        #expect(bill.coverCharge.cents == 1000)
        #expect(bill.total.cents == 3000)
    }

    @Test("Tariffa zero non aggiunge una riga fantasma al conto")
    func zeroIsInvisible() {
        let bill = Bill(lines: [line("A", cents: 1000, qty: 2)], covers: 4, coverChargeCents: 0, discountCents: 0)
        #expect(bill.coverCharge.cents == 0)
        #expect(bill.total.cents == 2000)
    }

    @Test("Il coperto si divide alla romana come tutto il resto")
    func splitsEvenly() {
        let bill = Bill(lines: [line("A", cents: 1000, qty: 2)], covers: 4, coverChargeCents: 250, discountCents: 0)
        #expect(splitEqually(bill.total, ways: 4).map(\.cents) == [750, 750, 750, 750])
    }

    /// Lo split per consumazione è l'unico che non parte dal totale: le righe se
    /// le prende chi le ha ordinate, il coperto non è di nessuno e si divide per
    /// il numero di parti. Se sparisse, la somma delle parti resterebbe sotto il
    /// dovuto e il tavolo non si chiuderebbe mai.
    @Test("Per consumazione il coperto si divide fra le parti, non sparisce")
    func consumptionKeepsTheCoverCharge() {
        let a = line("A", cents: 1000, qty: 1), b = line("B", cents: 600, qty: 1)
        let bill = Bill(lines: [a, b], covers: 2, coverChargeCents: 250, discountCents: 0)
        let parts = splitByConsumption(bill, parts: [[a.id], [b.id]])
        #expect(parts.map(\.cents) == [1250, 850])
        #expect(parts.reduce(Money.zero, +) == bill.total)
    }

    /// Il resto della divisione del coperto va sulle prime parti, come alla
    /// romana: tre parti su 5,00 di coperto fanno 167 + 167 + 166, mai 166×3.
    @Test("Il resto del coperto non si perde per strada")
    func consumptionDistributesTheRemainder() {
        let a = line("A", cents: 100, qty: 1), b = line("B", cents: 100, qty: 1)
        let c = line("C", cents: 100, qty: 1)
        let bill = Bill(lines: [a, b, c], covers: 2, coverChargeCents: 250, discountCents: 0)
        let parts = splitByConsumption(bill, parts: [[a.id], [b.id], [c.id]])
        #expect(parts.map(\.cents) == [267, 267, 266])
        #expect(parts.reduce(Money.zero, +) == bill.total)
    }

    @Test("Senza coperto lo split per consumazione è il subtotale delle righe")
    func consumptionWithoutCoverChargeIsJustTheLines() {
        let a = line("A", cents: 1000, qty: 1), b = line("B", cents: 600, qty: 1)
        let bill = Bill(lines: [a, b], covers: 2, coverChargeCents: 0, discountCents: 0)
        #expect(splitByConsumption(bill, parts: [[a.id], [b.id]]).map(\.cents) == [1000, 600])
    }

    /// Lo scontrino deve pareggiare con quello che si è incassato: se il coperto
    /// è nel dovuto ma non fra le righe del documento, la RT batte un totale più
    /// basso dei pagamenti.
    @Test("Lo scontrino porta il coperto come sua riga")
    func fiscalReceiptCarriesTheCoverCharge() throws {
        let bill = Bill(lines: [line("Margherita", cents: 800, qty: 2)],
                        covers: 2, coverChargeCents: 150, discountCents: 0)
        let receipt = try buildFiscalReceipt(bill: bill, payments: [])
        #expect(receipt.total == Money(cents: 1900))
        #expect(receipt.lines.count == 2)
        #expect(receipt.lines.last?.quantity == 2)
        #expect(receipt.lines.last?.unitPrice == Money(cents: 150))
    }

    @Test("Senza coperto lo scontrino non ha righe in più")
    func fiscalReceiptStaysTheSameWithoutCoverCharge() throws {
        let bill = Bill(lines: [line("Margherita", cents: 800, qty: 2)],
                        covers: 2, coverChargeCents: 0, discountCents: 0)
        #expect(try buildFiscalReceipt(bill: bill, payments: []).lines.count == 1)
    }
}
