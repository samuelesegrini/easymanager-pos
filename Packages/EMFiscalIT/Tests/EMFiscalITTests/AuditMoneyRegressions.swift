import Testing
import EMHardwareKit
import EMMoney
@testable import EMFiscalIT

// `FiscalReceipt.Line.total` era `unitPrice.cents * quantity` senza controlli:
// una quantità abbastanza grande faceva terminare il processo in cassa. La
// prova originale lo dimostrava con un exit test, e riportava `SIGTRAP`.

@Suite("Regressioni dell'audit — aritmetica del denaro")
struct AuditMoneyRegressions {
    @Test("Una quantità assurda si rifiuta invece di far terminare il processo")
    func absurdQuantityIsRejectedNotFatal() {
        #expect(throws: HardwareIssue.self) {
            _ = try FiscalReceipt.Line(
                description: "caffè",
                quantity: Int.max,
                unitPrice: Money(cents: 100),
                department: 1
            )
        }
    }

    @Test("Sopra la scala di una RT la riga non si costruisce")
    func aLineAboveTheFiscalCeilingIsRejected() {
        #expect(throws: HardwareIssue.self) {
            _ = try FiscalReceipt.Line(
                description: "lingotto",
                quantity: 1,
                unitPrice: Money(cents: FiscalReceipt.maxDocumentCents + 1),
                department: 1
            )
        }
    }

    @Test("Una quantità negativa non è uno sconto: è un reso")
    func negativeQuantityIsRejected() {
        #expect(throws: HardwareIssue.self) {
            _ = try FiscalReceipt.Line(
                description: "caffè", quantity: -1,
                unitPrice: Money(cents: 100), department: 1
            )
        }
    }

    @Test("La moltiplicazione dice di no invece di esplodere")
    func multiplicationReportsOverflow() {
        #expect(Money(cents: 100).multiplied(by: 3) == Money(cents: 300))
        #expect(Money(cents: Int.max).multiplied(by: 2) == nil)
        #expect(Money.sum([Money(cents: Int.max), Money(cents: 1)]) == nil)
    }
}
