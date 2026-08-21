import Foundation
import Testing
@testable import EMHardwareKit

@Suite("Hardware fiscal documents")
struct HardwareFiscalDocumentTests {
    @Test func saleDocumentExposesReceiptAndTotal() {
        let receipt = sampleReceipt()
        let document = HardwareFiscalDocument.sale(receipt)

        #expect(document.receipt == receipt)
        #expect(document.refund == nil)
        #expect(document.total == Money(cents: 800))
    }

    @Test func refundDocumentExposesRefundAndTotal() {
        let refund = FiscalRefund(
            lines: [sampleLine()],
            originalDocumentNumber: "DOC-1",
            originalDate: Date(timeIntervalSince1970: 0)
        )
        let document = HardwareFiscalDocument.refund(refund)

        #expect(document.receipt == nil)
        #expect(document.refund == refund)
        #expect(document.total == Money(cents: 800))
    }

    @Test func suspendedSettlementKeepsOriginalReference() {
        let reference = FiscalReceipt.Reference(
            documentNumber: "SOSP-1",
            date: Date(timeIntervalSince1970: 100)
        )
        let receipt = FiscalReceipt(
            lines: [sampleLine()],
            payments: [.init(method: .contanti, amount: Money(cents: 800))],
            reference: reference
        )
        let document = HardwareFiscalDocument.suspendedSettlement(receipt)

        #expect(document.receipt?.reference == reference)
        #expect(document.total == Money(cents: 800))
    }

    private func sampleReceipt() -> FiscalReceipt {
        FiscalReceipt(
            lines: [sampleLine()],
            payments: [.init(method: .contanti, amount: Money(cents: 800))]
        )
    }

    private func sampleLine() -> FiscalReceipt.Line {
        FiscalReceipt.Line(description: "Margherita", quantity: 1, unitPrice: Money(cents: 800), department: 1)
    }
}
