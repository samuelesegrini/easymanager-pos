import Testing
import EMHardwareKit
import EMMoney
import EMFiscalITTesting
@testable import EMFiscalIT

@Suite("Operazioni fiscali sull'hub")
struct FiscalHubOperationsTests {
    @Test func hubFiscalIssueUsesRegisteredFiscalDevice() async throws {
        let hub = HardwareHub()
        let fiscal = MockFiscalDevice(documentPrefix: "FISC")
        let receipt = FiscalReceipt(
            lines: [try .init(description: "Pane", quantity: 2, unitPrice: Money(cents: 150), department: 1)],
            payments: [.init(method: .contanti, amount: Money(cents: 300))]
        )
        try await hub.registerFiscalDevice(fiscal)

        let outcome = try await hub.issue(.sale(receipt))

        #expect(outcome.documentNumber == "FISC-1")
        #expect(await fiscal.issuedDocuments() == [.sale(receipt)])
    }
}
