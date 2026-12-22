import EMCheckoutTesting
import EMMoney
import EMOrderTaking
import Foundation
import Testing
@testable import EMCheckout

/// Un POS che tace non ha rifiutato. Trattarlo come un rifiuto fa ripassare la
/// carta a chi ha già pagato: questi test fissano che non succeda più.
@MainActor
@Suite("Pagamenti con carta dall'esito incerto")
struct TerminalPaymentTests {
    private let total = Money(cents: 800)

    private func makeStore(_ cents: Int = 800) -> InMemoryCheckoutStore {
        InMemoryCheckoutStore(
            order: checkoutOrder(id: CheckoutFixtures.orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: cents)]
        )
    }

    private func makeModel(
        _ store: InMemoryCheckoutStore,
        terminal: (any CheckoutPaymentAuthorizing)?,
        fiscal: any CheckoutFiscalIssuing = MockCheckoutFiscalDevice(),
        configuration: CheckoutConfiguration = CheckoutConfiguration()
    ) -> CheckoutModel {
        CheckoutModel(
            orderId: CheckoutFixtures.orderId, staffId: nil,
            orders: store, checkout: store, loyalty: store,
            fiscal: fiscal, terminal: terminal, configuration: configuration
        )
    }

    private func record(
        _ authorization: CheckoutPaymentAuthorization, at date: Date?
    ) -> CheckoutTerminalRecord {
        CheckoutTerminalRecord(authorization: authorization, completedAt: date, summary: "STAN 7")
    }

    @Test("Senza risposta il conto si ferma, e la carta non riparte")
    func silenceBlocksASecondCharge() async {
        let store = makeStore()
        let terminal = UnresponsiveCheckoutPaymentDevice()
        let model = makeModel(store, terminal: terminal)
        await model.load()

        let outcome = await model.takeElectronic(total)

        #expect(outcome == .uncertain(reason: "no-response"))
        #expect(model.pendingTerminalPayment?.amount == total)
        #expect(!model.capabilities.canRecordPayment)
        guard case .verifyTerminalPayment = model.recommendedAction else {
            Issue.record("la prossima azione è verificare: \(model.recommendedAction)")
            return
        }

        _ = await model.takeElectronic(total)
        _ = await model.takeCash(total)

        #expect(await terminal.requestedAmounts() == [total], "un solo addebito possibile")
        #expect(model.payments.isEmpty)
    }

    @Test("Con due terminali l'importo va a quello scelto, e la verifica a chi l'ha ricevuto")
    func twoTerminals() async {
        let store = makeStore()
        let carte = NamedTerminal(terminalID: "carte", displayName: "Carte", outcome: .cancelled)
        let satispay = NamedTerminal(terminalID: "satispay", displayName: "Satispay",
                                     outcome: .uncertain(reason: "rete"))
        let model = CheckoutModel(
            orderId: CheckoutFixtures.orderId, staffId: nil,
            orders: store, checkout: store, loyalty: store,
            fiscal: MockCheckoutFiscalDevice(), terminals: [carte, satispay],
            configuration: CheckoutConfiguration()
        )
        await model.load()
        #expect(model.state.terminalChoices.map(\.name) == ["Carte", "Satispay"])
        #expect(model.state.selectedTerminalID == "carte")

        model.selectTerminal(id: "sconosciuto")
        #expect(await model.takeElectronic(total) == .cancelled)
        model.selectTerminal(id: "satispay")
        #expect(await model.takeElectronic(total) == .uncertain(reason: "rete"))
        #expect(model.pendingTerminalPayment?.terminalID == "satispay")

        // Cambiare terminale nel frattempo non cambia a chi si chiede l'esito.
        model.selectTerminal(id: "carte")
        _ = await model.verifyPendingTerminalPayment()
        #expect(model.terminalFinding == .lastDeclined(summary: "satispay"))
    }

    @Test("Il pagamento in sospeso si ritrova riaprendo il conto da un'altra postazione")
    func pendingSurvivesTheModel() async {
        let store = makeStore()
        let first = makeModel(store, terminal: UnresponsiveCheckoutPaymentDevice())
        await first.load()
        _ = await first.takeElectronic(total)

        let second = makeModel(store, terminal: nil)
        await second.load()

        #expect(second.pendingTerminalPayment?.id == first.pendingTerminalPayment?.id)
        #expect(!second.capabilities.canTakeCash)
    }

    @Test("Un'approvazione di quei minuti si registra da sola, una volta sola")
    func recentApprovalIsRecorded() async {
        let store = makeStore()
        let model = makeModel(store, terminal: UnresponsiveCheckoutPaymentDevice(
            lastOperation: record(.approved(reference: "STAN 7"), at: Date())
        ))
        await model.load()
        _ = await model.takeElectronic(total)

        #expect(await model.verifyPendingTerminalPayment() == .approved(reference: "STAN 7"))
        #expect(await model.verifyPendingTerminalPayment() == nil)

        #expect(model.pendingTerminalPayment == nil)
        #expect(model.payments.map(\.posReference) == ["STAN 7"])
        #expect(model.outstanding == .zero)
    }

    @Test("Un'approvazione vecchia non è questo pagamento: decide una persona")
    func oldApprovalIsNotTrusted() async {
        let store = makeStore()
        let model = makeModel(store, terminal: UnresponsiveCheckoutPaymentDevice(
            lastOperation: record(.approved(reference: "STAN 6"), at: Date(timeIntervalSinceNow: -600))
        ))
        await model.load()
        _ = await model.takeElectronic(total)
        _ = await model.verifyPendingTerminalPayment()

        #expect(model.terminalFinding == .otherApproved(summary: "STAN 7"))
        #expect(model.payments.isEmpty)
        #expect(model.pendingTerminalPayment != nil)
    }

    @Test("Un rifiuto letto dopo non scioglie il dubbio da solo")
    func aLaterDeclineStillAsksAPerson() async {
        let store = makeStore()
        let model = makeModel(store, terminal: UnresponsiveCheckoutPaymentDevice(
            lastOperation: record(.declined(reason: "KO"), at: nil)
        ))
        await model.load()
        _ = await model.takeElectronic(total)
        _ = await model.verifyPendingTerminalPayment()
        #expect(model.terminalFinding == .lastDeclined(summary: "STAN 7"))

        let result = await model.resolvePendingTerminalPayment(.notPaid)

        guard case .succeeded = result else {
            Issue.record("la decisione doveva passare: \(result)")
            return
        }
        #expect(model.pendingTerminalPayment == nil)
        #expect(model.capabilities.canTakeCash)
    }

    @Test("«Ha pagato» registra l'incasso")
    func aPersonCanConfirmThePayment() async {
        let store = makeStore()
        let model = makeModel(store, terminal: UnresponsiveCheckoutPaymentDevice())
        await model.load()
        _ = await model.takeElectronic(total)

        _ = await model.resolvePendingTerminalPayment(.paid(reference: "123"))

        #expect(model.payments.map(\.posReference) == ["123"])
        #expect(model.outstanding == .zero)
    }

    @Test("Se l'importo non è mai partito si può riprovare subito")
    func notSentIsSafeToRetry() async {
        let store = makeStore()
        let model = makeModel(store, terminal: ThrowingTerminal(
            error: CheckoutPaymentNotSent(reason: "spento")
        ))
        await model.load()
        _ = await model.takeElectronic(total)

        #expect(model.lastFailure == .paymentNotSent("spento"))
        #expect(model.pendingTerminalPayment == nil)
        #expect(await store.terminalAttempt == nil)
        #expect(model.capabilities.canTakeElectronic)
    }

    @Test("Un errore qualunque del terminale è un dubbio, non un rifiuto")
    func anyOtherErrorIsUncertain() async {
        let store = makeStore()
        let model = makeModel(store, terminal: ThrowingTerminal(error: CancellationError()))
        await model.load()
        _ = await model.takeElectronic(total)

        #expect(model.pendingTerminalPayment != nil)
    }

    @Test("Chiudere la schermata non perde un'approvazione")
    func cancellationDoesNotLoseAnApproval() async {
        let store = makeStore()
        let model = makeModel(store, terminal: SlowApprovingTerminal())
        await model.load()

        let screen = Task { await model.takeElectronic(total) }
        try? await Task.sleep(for: .milliseconds(20))
        screen.cancel()
        _ = await screen.value

        #expect(await store.payments.count == 1)
    }

    @Test("La finestra di riconoscimento parte dal minuto dell'invio e dura cinque minuti",
          arguments: [(-61.0, false), (-1.0, true), (0, true), (239, true), (301, false)])
    func matchWindow(offset: Double, expected: Bool) {
        // Le 12:00:30: il POS scrive 12:00, cioè trenta secondi prima dell'invio.
        let start = Date(timeIntervalSinceReferenceDate: 60 * 1000 + 30)
        let attempt = CheckoutTerminalAttempt(
            id: UUID(), orderID: UUID(), amount: total, terminalID: "t", startedAt: start
        )
        let operation = record(.approved(reference: "1"), at: start.addingTimeInterval(offset))
        #expect(terminalRecordMatches(operation, attempt: attempt) == expected)
    }
}

@MainActor
@Suite("Servizio con la RT ferma")
struct ClosingWithoutReceiptTests {
    private func makeModel(
        fiscal: any CheckoutFiscalIssuing = MockCheckoutFiscalDevice(),
        configuration: CheckoutConfiguration = CheckoutConfiguration(allowsClosingWithoutReceipt: true)
    ) -> (CheckoutModel, InMemoryCheckoutStore) {
        let store = InMemoryCheckoutStore(
            order: checkoutOrder(id: CheckoutFixtures.orderId, covers: 0, coverChargeCents: 0),
            lines: [
                CheckoutFixtures.orderLine("Margherita", cents: 800),
                CheckoutFixtures.orderLine("Vino", cents: 500, vatRate: 22),
            ]
        )
        return (CheckoutModel(
            orderId: CheckoutFixtures.orderId, staffId: nil,
            orders: store, checkout: store, loyalty: store,
            fiscal: fiscal, terminal: nil, configuration: configuration
        ), store)
    }

    @Test("Un conto pagato si chiude da regolarizzare, una volta sola")
    func paidBillClosesWithoutReceipt() async throws {
        let (model, store) = makeModel()
        await model.load()
        #expect(!model.canCloseWithoutReceipt, "prima si paga")
        _ = await model.takeCash(model.outstanding)

        try await model.closeWithoutReceipt(reason: "rt-ferma")

        #expect(await store.fiscalDocuments.map(\.kind) == [.emergenza])
        #expect(model.phase == .closedWithoutReceipt)
        #expect(!model.canCloseWithoutReceipt)
        #expect(!model.capabilities.canSettle, "battere dopo sarebbe un doppio corrispettivo")
    }

    @Test("Senza il permesso della configurazione non si chiude")
    func disabledByDefault() async {
        let (model, _) = makeModel(configuration: CheckoutConfiguration())
        await model.load()
        _ = await model.takeCash(model.outstanding)

        await #expect(throws: CheckoutFailure.closingWithoutReceiptDisabled) {
            try await model.closeWithoutReceipt(reason: "x")
        }
    }

    @Test("Senza RT non si batte, ma si incassa e si chiude")
    func noFiscalDevice() async {
        let (model, _) = makeModel(configuration: CheckoutConfiguration(
            hasFiscalDevice: false, allowsClosingWithoutReceipt: true
        ))
        await model.load()
        _ = await model.takeCash(model.outstanding)

        await #expect(throws: CheckoutFailure.fiscalDeviceMissing) { _ = try await model.settle() }
        #expect(model.canCloseWithoutReceipt)
    }

    @Test("Una RT muta lascia il dubbio, e lo scontrino uscito si registra col suo numero")
    func printedReceiptIsRecorded() async throws {
        let (model, store) = makeModel(fiscal: SilentFiscalDevice())
        await model.load()
        _ = await model.takeCash(model.outstanding)
        await #expect(throws: CheckoutFailure.fiscalOutcomeUnknown) { _ = try await model.settle() }
        #expect(model.fiscalOutcomeUnknown)

        try await model.recordPrintedReceipt(documentNumber: "0042-0007")

        #expect(!model.fiscalOutcomeUnknown)
        #expect(await store.fiscalDocuments.map(\.docNumber) == ["0042-0007"])
    }

    @Test("Lo scomposto per aliquota fa il totale, sconto compreso")
    func breakdownAddsUp() throws {
        let bill = Bill(
            lines: [
                CheckoutFixtures.orderLine("Margherita", cents: 800),
                CheckoutFixtures.orderLine("Vino", cents: 500, vatRate: 22),
            ],
            covers: 2, coverChargeCents: 150, discountCents: 100
        )
        let receipt = try buildBalancedFiscalReceipt(
            bill: bill, payments: [CheckoutFixtures.payment(cents: bill.total.cents)]
        )
        let breakdown = checkoutVATBreakdown(of: receipt.lines)

        #expect(breakdown.map(\.rate) == [10, 22])
        #expect(breakdown.reduce(0) { $0 + $1.gross.cents } == bill.total.cents)
    }
}

@MainActor
@Suite("Dati del cliente sullo scontrino")
struct ReceiptCustomerTests {
    @Test("Il codice si riconosce dalla forma e dal carattere di controllo")
    func recognition() {
        #expect(CheckoutReceiptCustomer(" yydlx8f5 ") == .lottery("YYDLX8F5"))
        #expect(CheckoutReceiptCustomer("RSSMRA85T10A562S") == .taxCode("RSSMRA85T10A562S"))
        #expect(CheckoutReceiptCustomer("RSSMRA85T10A562T") == nil)
        #expect(CheckoutReceiptCustomer("00743110157") == .vatNumber("00743110157"))
        #expect(CheckoutReceiptCustomer("00743110158") == nil)
        #expect(CheckoutReceiptCustomer("00000000000") == nil)
        #expect(CheckoutReceiptCustomer("") == nil)
    }

    @Test("La lotteria chiede un conto pagato tutto con carta", arguments: [true, false])
    func lotteryNeedsCard(cash: Bool) async {
        let store = InMemoryCheckoutStore(
            order: checkoutOrder(id: CheckoutFixtures.orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)]
        )
        let fiscal = MockCheckoutFiscalDevice()
        let model = CheckoutModel(
            orderId: CheckoutFixtures.orderId, staffId: nil,
            orders: store, checkout: store, loyalty: store,
            fiscal: fiscal, terminal: MockCheckoutPaymentDevice()
        )
        await model.load()
        model.setReceiptCustomer(.lottery("YYDLX8F5"))
        if cash {
            _ = await model.takeCash(model.outstanding)
            await #expect(throws: CheckoutFailure.lotteryNeedsElectronicPayment) {
                _ = try await model.settle()
            }
        } else {
            _ = await model.takeElectronic(model.outstanding)
            _ = try? await model.settle()
            #expect(await fiscal.issuedReceipts().first?.customer == .lottery("YYDLX8F5"))
        }
    }
}

private struct NamedTerminal: CheckoutPaymentAuthorizing {
    let terminalID: String
    let displayName: String
    let outcome: CheckoutPaymentAuthorization

    func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization { outcome }
    func lastOperation() async throws -> CheckoutTerminalRecord? {
        CheckoutTerminalRecord(authorization: .declined(reason: ""), completedAt: nil, summary: terminalID)
    }
}

private struct ThrowingTerminal: CheckoutPaymentAuthorizing {
    let error: any Error
    func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization { throw error }
}

private struct SlowApprovingTerminal: CheckoutPaymentAuthorizing {
    func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization {
        try await Task.sleep(for: .milliseconds(80))
        return .approved(reference: "LENTO")
    }
}

private struct SilentFiscalDevice: CheckoutFiscalIssuing {
    struct Silence: Error {}
    func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance { throw Silence() }
}
