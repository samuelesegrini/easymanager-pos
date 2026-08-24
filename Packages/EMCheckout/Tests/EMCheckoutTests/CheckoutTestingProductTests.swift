import Foundation
import Testing
import EMHardwareKit
import EMMoney
import EMCheckoutTesting
@testable import EMCheckout

@Suite("Doppi deterministici")
struct DeterministicDeviceTests {
    @Test("Una riga fiscale non può diventare una vendita negativa")
    func fiscalLinesRejectNegativeUnitPrices() {
        #expect(throws: CheckoutFiscalValidationFailure.unitPriceNegative) {
            _ = try CheckoutFiscalReceipt.Line(
                description: "Reso mascherato",
                quantity: 1,
                unitPrice: Money(cents: -100),
                department: 1
            )
        }
    }

    @Test("Una riga sconto richiede un importo strettamente negativo")
    func discountLinesRequireNegativeUnitPrices() throws {
        #expect(throws: CheckoutFiscalValidationFailure.discountUnitPriceNotNegative) {
            _ = try CheckoutFiscalReceipt.Line(
                description: "Sconto",
                quantity: 1,
                unitPrice: .zero,
                department: 1,
                kind: .discount
            )
        }

        let line = try CheckoutFiscalReceipt.Line(
            description: "Sconto",
            quantity: 1,
            unitPrice: Money(cents: -100),
            department: 1,
            kind: .discount
        )
        #expect(line.kind == .discount)
    }

    @Test("Il registratore mock conserva i documenti emessi")
    func mockCheckoutFiscalDeviceStoresReceipts() async throws {
        let register = MockCheckoutFiscalDevice(documentPrefix: "TEST")
        let receipt = CheckoutFiscalReceipt(
            lines: [
                try CheckoutFiscalReceipt.Line(
                    description: "Margherita",
                    quantity: 1,
                    unitPrice: Money(cents: 800),
                    department: 2
                ),
            ],
            payments: [
                CheckoutFiscalReceipt.Payment(method: .contanti, amount: Money(cents: 800)),
            ]
        )

        let outcome = try await register.issue(.sale(receipt))

        #expect(outcome.documentNumber == "TEST-1")
        #expect(await register.issuedReceipts() == [receipt])
    }
}

@Suite("Fixture di cassa")
struct CheckoutFixtureTests {
    @Test("La fixture preview calcola il residuo con la logica reale")
    func previewFixtureUsesRealOutstandingCalculation() {
        let fixture = CheckoutPreviewFixture.partiallyPaid

        #expect(fixture.outstanding == outstanding(total: fixture.bill.total, payments: fixture.payments))
        #expect(fixture.outstanding > .zero)
    }
}

/// Il doppio in memoria è un prodotto spedito, non un `#if`: la stessa cassa
/// gira su di lui senza database, RT o POS. È la ragione per cui il target che
/// spedisce non porta più dentro trait che cambiano cosa esiste.
@MainActor
@Suite("Cassa in memoria")
struct InMemoryCheckoutStoreTests {
    private func model(
        fixture: CheckoutPreviewFixture = .openTable
    ) -> (CheckoutModel, InMemoryCheckoutStore) {
        let orderID = UUID()
        let store = InMemoryCheckoutStore(fixture: fixture, orderID: orderID)
        let model = CheckoutModel(
            orderId: orderID,
            staffId: nil,
            orders: store,
            checkout: store,
            loyalty: store,
            fiscal: MockCheckoutFiscalDevice(),
            terminal: MockCheckoutPaymentDevice()
        )
        return (model, store)
    }

    @Test("Un conto si incassa e si salda senza toccare niente di vero")
    func aBillIsPaidAndSettledWithoutAnythingLive() async throws {
        let (model, store) = model()
        await model.load()

        #expect(model.outstanding > .zero)
        _ = await model.takeCash(model.outstanding)
        #expect(model.outstanding == .zero)
        #expect(model.capabilities.canSettle)

        let emissione = try await model.settle()
        #expect(emissione.documentNumber.hasPrefix("DOC"))
        #expect(await store.fiscalDocuments.count == 1)
        #expect(await store.payments.count == 1)
    }

    @Test("Lo store dichiara le capability che ha davvero")
    func theStoreDeclaresWhatItCanDo() async {
        let (model, _) = model()
        await model.load()

        #expect(model.supportsCashierAdjustments)
        _ = await model.recordTip(Money(cents: 200))
        #expect(model.tip == Money(cents: 200))
    }

    @Test("Il residuo della fixture è quello che la cassa calcola")
    func theFixtureAgreesWithTheModel() async {
        let (model, _) = model(fixture: .partiallyPaid)
        await model.load()

        #expect(model.outstanding == CheckoutPreviewFixture.partiallyPaid.outstanding)
    }
}
