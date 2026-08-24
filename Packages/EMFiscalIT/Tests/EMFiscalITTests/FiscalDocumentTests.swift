import Foundation
import Testing
import EMHardwareKit
import EMMoney
@testable import EMFiscalIT

@Suite("Hardware fiscal documents")
struct HardwareFiscalDocumentTests {
    @Test func saleDocumentExposesReceiptAndTotal() throws {
        let receipt = try sampleReceipt()
        let document = HardwareFiscalDocument.sale(receipt)

        #expect(document.receipt == receipt)
        #expect(document.refund == nil)
        #expect(document.total == Money(cents: 800))
    }

    @Test func refundDocumentExposesRefundAndTotal() throws {
        let refund = FiscalRefund(
            lines: [try sampleLine()],
            originalDocumentNumber: "DOC-1",
            originalDate: Date(timeIntervalSince1970: 0)
        )
        let document = HardwareFiscalDocument.refund(refund)

        #expect(document.receipt == nil)
        #expect(document.refund == refund)
        #expect(document.total == Money(cents: 800))
    }

    @Test func suspendedSettlementKeepsOriginalReference() throws {
        let reference = FiscalReceipt.Reference(
            documentNumber: "SOSP-1",
            date: Date(timeIntervalSince1970: 100)
        )
        let receipt = FiscalReceipt(
            lines: [try sampleLine()],
            payments: [.init(method: .contanti, amount: Money(cents: 800))],
            reference: reference
        )
        let document = HardwareFiscalDocument.suspendedSettlement(receipt)

        #expect(document.receipt?.reference == reference)
        #expect(document.total == Money(cents: 800))
    }

    private func sampleReceipt() throws -> FiscalReceipt {
        FiscalReceipt(
            lines: [try sampleLine()],
            payments: [.init(method: .contanti, amount: Money(cents: 800))]
        )
    }

    private func sampleLine() throws -> FiscalReceipt.Line {
        try FiscalReceipt.Line(description: "Margherita", quantity: 1, unitPrice: Money(cents: 800), department: 1)
    }
}
