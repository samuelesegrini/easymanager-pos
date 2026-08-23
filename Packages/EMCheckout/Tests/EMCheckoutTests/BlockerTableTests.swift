import Foundation
import Testing
import EMCore
import EMMoney
@testable import EMCheckout

/// La tabella dei blocchi è l'unica derivazione: capability, prontezza e azione
/// consigliata la leggono, non la rifanno. Questi test la fissano intenzione per
/// intenzione, perché è dove le sei derivazioni precedenti si erano allontanate
/// senza che niente lo dicesse.
@Suite("Tabella dei blocchi")
struct BlockerTableTests {
    private func session(
        lines: Int = 1,
        covers: Int = 0,
        coverChargeCents: Int = 0,
        outstanding: Int = 0,
        customer: Bool = false,
        isSuspended: Bool = false,
        emitted: Set<FiscalDocumentKind> = []
    ) -> CheckoutSession {
        CheckoutSession(
            bill: Bill(
                lines: (0 ..< lines).map { _ in CheckoutFixtures.orderLine(cents: 1_000) },
                covers: covers,
                coverChargeCents: coverChargeCents,
                discountCents: 0
            ),
            payments: [],
            customer: customer ? CustomerPoints.previewList.first : nil,
            outstanding: Money(cents: outstanding),
            isSuspended: isSuspended,
            emittedFiscalKinds: emitted
        )
    }

    private func context(
        _ session: CheckoutSession,
        redeemablePoints: Int = 0,
        scenario: CheckoutScenario = .restaurant,
        paymentPolicy: CheckoutPaymentPolicy = .standard,
        lastFiscalEmission: FiscalEmissionResult? = nil
    ) -> CheckoutBlockerContext {
        CheckoutBlockerContext(
            session: session,
            redeemablePoints: redeemablePoints,
            scenario: scenario,
            paymentPolicy: paymentPolicy,
            lastFiscalEmission: lastFiscalEmission
        )
    }

    // MARK: - Saldo

    @Test("Un conto valido e pagato non ha blocchi al saldo")
    func paidValidBillHasNoSettlementBlockers() {
        let blockers = checkoutBlockers(for: .settle, in: context(session()))
        #expect(blockers.isEmpty)
    }

    @Test("Il saldo si blocca su residuo, conto vuoto, conto invalido e documento già emesso")
    func settlementBlockers() {
        #expect(checkoutBlockers(for: .settle, in: context(session(outstanding: 500)))
            == [.notFullyPaid(Money(cents: 500))])
        #expect(checkoutBlockers(for: .settle, in: context(session(lines: 0)))
            == [.emptyBill])
        #expect(checkoutBlockers(for: .settle, in: context(session(covers: -1)))
            == [.invalidBill([.negativeCovers(-1)])])
        #expect(checkoutBlockers(for: .settle, in: context(session(emitted: [.scontrino])))
            .contains { if case .alreadyFiscalized = $0 { return true } else { return false } })
    }

    // MARK: - Sospeso

    @Test("Il sospeso vuole un cliente, uno scenario che lo preveda e un residuo")
    func suspensionBlockers() {
        let noCustomer = checkoutBlockers(for: .suspend, in: context(session(outstanding: 500)))
        #expect(noCustomer == [.missingCustomer])

        let retail = checkoutBlockers(
            for: .suspend,
            in: context(session(outstanding: 500, customer: true), scenario: .retail)
        )
        #expect(retail == [.suspendedBillsNotSupported(.retail)])

        let nothing = checkoutBlockers(
            for: .suspend,
            in: context(session(outstanding: 0, customer: true))
        )
        #expect(nothing == [.nothingToSuspend])
    }

    /// Divergenza risolta: le capability elencavano `.alreadySuspended` fra i
    /// motivi ma `canSuspend` non lo guardava, e la prontezza al sospeso non lo
    /// nominava affatto. Vince la regola più severa.
    @Test("Un conto già sospeso non si sospende una seconda volta")
    func alreadySuspendedBlocksSuspension() {
        let session = session(outstanding: 500, customer: true, isSuspended: true)

        #expect(checkoutBlockers(for: .suspend, in: context(session)).contains(.alreadySuspended))
        #expect(!checkoutCapabilities(for: session, redeemablePoints: 0).canSuspend)
        #expect(!checkoutReadinessForSuspension(session: session).isReady)
    }

    // MARK: - Pagamenti

    @Test("Un metodo spento dalla policy blocca il proprio pagamento")
    func disabledMethodBlocksItsPayment() {
        let policy = CheckoutPaymentPolicy(enabledMethods: [.contanti])
        let ctx = context(session(outstanding: 500), paymentPolicy: policy)

        #expect(checkoutBlockers(for: .recordPayment(.contanti), in: ctx).isEmpty)
        #expect(checkoutBlockers(for: .recordPayment(.pos), in: ctx)
            == [.paymentMethodDisabled(.pos)])
        #expect(checkoutBlockers(for: .recordPayment(.buonoPasto), in: ctx)
            == [.paymentMethodDisabled(.buonoPasto)])
    }

    @Test("Senza residuo nessun metodo incassa")
    func noOutstandingBlocksEveryMethod() {
        let ctx = context(session(outstanding: 0))
        for method in [PaymentMethodDB.contanti, .pos, .buonoPasto] {
            #expect(checkoutBlockers(for: .recordPayment(method), in: ctx)
                == [.noOutstandingAmount])
        }
    }

    /// Il POS manuale ha due modi di essere spento, e dicono cose diverse: il
    /// metodo disabilitato del tutto, o il metodo attivo ma senza digitazione a
    /// mano. Confonderli manda il cassiere a cercare la causa sbagliata.
    @Test("Il POS manuale distingue metodo spento e digitazione vietata")
    func manualElectronicReferenceDistinguishesItsTwoBlocks() {
        let methodOff = context(
            session(outstanding: 500),
            paymentPolicy: CheckoutPaymentPolicy(enabledMethods: [.contanti])
        )
        #expect(checkoutBlockers(for: .enterManualElectronicReference, in: methodOff)
            == [.paymentMethodDisabled(.pos)])

        let manualOff = context(
            session(outstanding: 500),
            paymentPolicy: CheckoutPaymentPolicy(allowsManualElectronicReference: false)
        )
        #expect(checkoutBlockers(for: .enterManualElectronicReference, in: manualOff)
            == [.manualElectronicPaymentDisabled])
    }

    // MARK: - Punti

    @Test("Il riscatto vuole residuo, cliente e punti")
    func redeemBlockers() {
        #expect(checkoutBlockers(for: .redeemPoints, in: context(session(outstanding: 500), redeemablePoints: 10))
            == [.missingCustomer])
        #expect(checkoutBlockers(
            for: .redeemPoints,
            in: context(session(outstanding: 500, customer: true), redeemablePoints: 0)
        ) == [.noRedeemablePoints])
    }

    // MARK: - Riconciliazione

    /// Una riconciliazione pendente ferma ogni intenzione: la RT ha stampato
    /// qualcosa che il registro locale non conosce.
    @Test("La riconciliazione pendente blocca ogni intenzione")
    func pendingReconciliationBlocksEverything() {
        let emission = FiscalEmissionResult(
            kind: .scontrino, orderId: nil, parentDocumentId: nil,
            documentNumber: "DOC-1", total: Money(cents: 100),
            transmissionStatus: .ok, transmissionDetail: nil, rawResponse: nil,
            stampedOrder: false, recordedDocumentId: nil, registryFailureMessage: "offline"
        )
        let ctx = context(session(outstanding: 500, customer: true), lastFiscalEmission: emission)

        for intent in checkoutIntents(paymentPolicy: .standard) {
            #expect(
                checkoutBlockers(for: intent, in: ctx).contains(.needsReconciliation(emission)),
                "l'intenzione \(intent) doveva essere bloccata dalla riconciliazione"
            )
        }
    }

    // MARK: - La proprietà che la fusione esiste per garantire

    @Test("Capability e prontezza non possono divergere: leggono la stessa tabella")
    func capabilitiesAndReadinessCannotDiverge() {
        let sessions = [
            session(),
            session(outstanding: 500),
            session(lines: 0),
            session(covers: -3),
            session(outstanding: 500, customer: true),
            session(outstanding: 500, customer: true, isSuspended: true),
            session(emitted: [.scontrino]),
        ]

        for session in sessions {
            let capabilities = checkoutCapabilities(for: session, redeemablePoints: 0)
            #expect(capabilities.canSettle == checkoutReadinessForSettlement(session: session).isReady)
            #expect(capabilities.canSuspend == checkoutReadinessForSuspension(session: session).isReady)
        }
    }
}
