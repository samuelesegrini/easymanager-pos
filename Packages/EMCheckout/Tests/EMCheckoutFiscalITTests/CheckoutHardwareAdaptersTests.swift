import EMCheckout
import EMCheckoutFiscalIT
import EMFiscalIT
import EMFiscalITTesting
import EMHardwareKit
import EMHardwareKitTesting
import EMMoney
import Testing

@Suite("Checkout Italian hardware adapters")
struct CheckoutHardwareAdaptersTests {
    @Test("Maps payment outcomes from the routed terminal")
    func mapsPaymentOutcome() async throws {
        let hub = HardwareHub()
        try await hub.registerPaymentDevice(
            MockPaymentDevice(outcome: .approved(reference: "CARD-7"))
        )
        let authorizer = HardwareCheckoutPaymentAuthorizer(hub: hub)

        let outcome = try await authorizer.authorize(Money(cents: 1_250))

        #expect(outcome == .approved(reference: "CARD-7"))
    }

    @Test("Maps a country-neutral sale into the Italian fiscal driver")
    func mapsFiscalSale() async throws {
        let hub = HardwareHub()
        let device = MockFiscalDevice(documentPrefix: "RT")
        try await hub.registerFiscalDevice(device)
        let issuer = HardwareCheckoutFiscalIssuer(hub: hub)
        let receipt = CheckoutFiscalReceipt(
            lines: [
                try .init(
                    description: "Lunch",
                    quantity: 1,
                    unitPrice: Money(cents: 1_250),
                    department: 2
                ),
            ],
            payments: [.init(method: .elettronico, amount: Money(cents: 1_250))]
        )

        let outcome = try await issuer.issue(.sale(receipt))

        #expect(outcome.documentNumber == "RT-1")
        #expect(await device.issuedDocuments() == [
            .sale(FiscalReceipt(
                lines: [
                    try .init(
                        description: "Lunch",
                        quantity: 1,
                        unitPrice: Money(cents: 1_250),
                        department: 2
                    ),
                ],
                payments: [.init(method: .elettronico, amount: Money(cents: 1_250))]
            )),
        ])
    }

    @Test("A refusal proves nothing was printed")
    func refusalIsNotPrinted() async throws {
        let issuer = HardwareCheckoutFiscalIssuer(hub: HardwareHub())
        let receipt = CheckoutFiscalReceipt(
            lines: [try .init(description: "Lunch", quantity: 1, unitPrice: Money(cents: 1_250), department: 2)],
            payments: [.init(method: .contanti, amount: Money(cents: 1_250))]
        )

        await #expect(throws: CheckoutFiscalNotPrinted.self) {
            try await issuer.issue(.sale(receipt))
        }
    }

    @Test("The amount never reaches a missing terminal")
    func missingTerminalIsNotSent() async {
        let authorizer = HardwareCheckoutPaymentAuthorizer(hub: HardwareHub())

        await #expect(throws: CheckoutPaymentNotSent.self) {
            try await authorizer.authorize(Money(cents: 1_250))
        }
    }

    @Test("The amount goes to the chosen payment device")
    func chosenDevice() async throws {
        let hub = HardwareHub()
        try await hub.registerPaymentDevice(MockPaymentDevice(id: HardwareDeviceID("carte"), outcome: .cancelled))
        try await hub.registerAdditionalPaymentDevice(
            MockPaymentDevice(id: HardwareDeviceID("satispay"), outcome: .approved(reference: "S1")))

        let main = HardwareCheckoutPaymentAuthorizer(hub: hub)
        let other = HardwareCheckoutPaymentAuthorizer(hub: hub, deviceID: HardwareDeviceID("satispay"), displayName: "Satispay")

        #expect(await main.terminalID == "carte")
        #expect(try await main.authorize(Money(cents: 100)) == .cancelled)
        #expect(await other.terminalID == "satispay")
        #expect(try await other.authorize(Money(cents: 100)) == .approved(reference: "S1"))
    }

    @Test("An uncertain outcome stays uncertain")
    func uncertainOutcomeIsKept() async throws {
        let hub = HardwareHub()
        try await hub.registerPaymentDevice(MockPaymentDevice(outcome: .uncertain(reason: "timeout")))

        let outcome = try await HardwareCheckoutPaymentAuthorizer(hub: hub).authorize(Money(cents: 1_250))

        #expect(outcome == .uncertain(reason: "timeout"))
    }
}
