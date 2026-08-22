import Testing

#if MockHardware
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

@Suite("Trait MockHardware")
struct MockHardwareTraitTests {
    @Test("Il registratore mock conserva i documenti emessi")
    func mockCheckoutFiscalDeviceStoresReceipts() async throws {
        let register = MockCheckoutFiscalDevice(documentPrefix: "TEST")
        let receipt = FiscalReceipt(
            lines: [
                try FiscalReceipt.Line(
                    description: "Margherita",
                    quantity: 1,
                    unitPrice: Money(cents: 800),
                    department: 2
                ),
            ],
            payments: [
                FiscalReceipt.Payment(method: .contanti, amount: Money(cents: 800)),
            ]
        )

        let outcome = try await register.receipt(receipt)

        #expect(outcome.documentNumber == "TEST-1")
        #expect(await register.issuedReceipts() == [receipt])
    }
}
#endif

#if PreviewSupport
@testable import EMCheckout

@Suite("Trait PreviewSupport")
struct PreviewSupportTraitTests {
    @Test("La fixture preview calcola il residuo con la logica reale")
    func previewFixtureUsesRealOutstandingCalculation() {
        let fixture = CheckoutPreviewFixture.partiallyPaid

        #expect(fixture.outstanding == outstanding(total: fixture.bill.total, payments: fixture.payments))
        #expect(fixture.outstanding > .zero)
    }
}
#endif
