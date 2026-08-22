import Testing
import EMHardwareKit
import EMMoney
import EMFiscalITTesting
@testable import EMFiscalIT

@Suite("Mock fiscale")
struct MockFiscalDeviceTests {
    @Test func mockFiscalDeviceIssuesProgressiveOutcomes() async throws {
        let fiscal = MockFiscalDevice(documentPrefix: "TEST")
        let receipt = FiscalReceipt(
            lines: [try .init(description: "Caffe", quantity: 1, unitPrice: Money(cents: 120), department: 1)],
            payments: [.init(method: .contanti, amount: Money(cents: 120))]
        )

        let first = try await fiscal.receipt(receipt)
        let second = try await fiscal.receipt(receipt)

        #expect(first.documentNumber == "TEST-1")
        #expect(second.documentNumber == "TEST-2")
        #expect(await fiscal.issuedDocuments() == [.sale(receipt), .sale(receipt)])
    }
}
