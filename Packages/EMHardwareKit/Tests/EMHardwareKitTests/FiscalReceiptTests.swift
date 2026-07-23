import Testing
@testable import EMHardwareKit

/// Il totale di uno scontrino è denaro: si conta in centesimi interi, mai a virgola.

@Test func lineTotalMultipliesUnitPriceByQuantity() {
    let line = FiscalReceipt.Line(description: "Margherita", quantity: 3,
                                  unitPrice: Money(cents: 800), department: 1)
    #expect(line.total == Money(cents: 2400))
}

@Test(arguments: [
    (quantity: 1, expected: 800),
    (quantity: 2, expected: 1600),
    (quantity: 0, expected: 0),   // riga annullata: nessun addebito
])
func lineTotalScalesWithQuantity(_ c: (quantity: Int, expected: Int)) {
    let line = FiscalReceipt.Line(description: "X", quantity: c.quantity,
                                  unitPrice: Money(cents: 800), department: 1)
    #expect(line.total == Money(cents: c.expected))
}

@Test func receiptTotalSumsEveryLine() {
    let receipt = FiscalReceipt(
        lines: [
            .init(description: "Margherita", quantity: 2, unitPrice: Money(cents: 800), department: 1),
            .init(description: "Caffe", quantity: 1, unitPrice: Money(cents: 120), department: 2),
        ],
        payments: [.init(method: .contanti, amount: Money(cents: 1720))])
    #expect(receipt.total == Money(cents: 1720))
}

@Test func emptyReceiptTotalsToZeroNotToACrash() {
    #expect(FiscalReceipt(lines: [], payments: []).total == .zero)
}
