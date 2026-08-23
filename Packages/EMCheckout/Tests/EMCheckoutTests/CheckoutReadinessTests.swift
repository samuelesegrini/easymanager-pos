import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

struct CheckoutReadinessTests {
    @Test func settlementReadinessReportsOutstandingAmount() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: nil,
            outstanding: Money(cents: 800),
            isSuspended: false
        )

        let readiness = checkoutReadinessForSettlement(session: session)

        #expect(!readiness.isReady)
        #expect(readiness.issues == [.notFullyPaid(Money(cents: 800))])
    }

    @Test func suspensionReadinessRequiresCustomerAndOutstanding() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [CheckoutFixtures.payment(cents: 800, method: .contanti)],
            customer: nil,
            outstanding: .zero,
            isSuspended: false
        )

        let readiness = checkoutReadinessForSuspension(session: session)

        #expect(!readiness.isReady)
        #expect(readiness.issues == [.missingCustomer, .nothingToSuspend])
    }

    @Test func retailScenarioDisablesSuspendedBills() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: nil,
            outstanding: Money(cents: 800),
            isSuspended: false
        )

        let readiness = checkoutReadinessForSuspension(session: session, scenario: .retail)

        #expect(readiness.issues.contains(.suspendedBillsNotSupported(.retail)))
    }

    @Test func settlementPreviewUsesBalancedFiscalReceipt() throws {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [CheckoutFixtures.payment(cents: 800, method: .pos)],
            customer: nil,
            outstanding: .zero,
            isSuspended: false
        )

        let preview = try previewSettlementFiscalReceipt(session: session)

        #expect(preview.kind == .scontrino)
        #expect(preview.total == Money(cents: 800))
        #expect(preview.unpaid == .zero)
        #expect(preview.receipt.payments == [.init(method: .elettronico, amount: Money(cents: 800))])
    }

    @Test func suspensionPreviewAddsUnpaidAmount() throws {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [CheckoutFixtures.payment(cents: 300, method: .contanti)],
            customer: nil,
            outstanding: Money(cents: 500),
            isSuspended: false
        )

        let preview = try previewSuspensionFiscalReceipt(session: session)

        #expect(preview.kind == .scontrino)
        #expect(preview.unpaid == Money(cents: 500))
        #expect(preview.receipt.payments.contains(.init(method: .nonRiscosso, amount: Money(cents: 500))))
    }

    @Test func recoveryActionsReflectMissingLocalPersistence() {
        let emission = FiscalEmissionResult(
            kind: .scontrino,
            orderId: UUID(),
            parentDocumentId: nil,
            documentNumber: "DOC-42",
            total: Money(cents: 800),
            transmissionStatus: .ok,
            transmissionDetail: nil,
            rawResponse: nil,
            stampedOrder: false,
            recordedDocumentId: nil,
            registryFailureMessage: "offline"
        )

        let actions = checkoutRecoveryActions(for: emission)

        #expect(actions.contains(.retryOrderFiscalStamp(emission)))
        #expect(actions.contains(.retryFiscalDocumentRegistration(emission)))
        #expect(actions.contains(.openFiscalDiagnostics(emission)))
        #expect(actions.contains(.blockFiscalEmissionUntilReconciled(emission)))
    }

    @Test func registerSummaryGroupsPaymentsByMethod() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [
                CheckoutFixtures.payment(cents: 300, method: .contanti),
                CheckoutFixtures.payment(cents: 500, method: .pos)
            ],
            customer: nil,
            outstanding: Money(cents: 200),
            isSuspended: false
        )

        let summary = checkoutRegisterSummary(for: session, lastChangeDue: Money(cents: 100))

        #expect(summary.billTotal == Money(cents: 1_000))
        #expect(summary.paidTotal == Money(cents: 800))
        #expect(summary.cashTotal == Money(cents: 300))
        #expect(summary.electronicTotal == Money(cents: 500))
        #expect(summary.outstanding == Money(cents: 200))
        #expect(summary.lastChangeDue == Money(cents: 100))
    }

    @Test func recommendationSuggestsCollectingAvailablePaymentMethods() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: nil,
            outstanding: Money(cents: 1_000),
            isSuspended: false
        )

        let recommendation = checkoutRecommendedAction(
            for: session,
            redeemablePoints: 0,
            paymentPolicy: CheckoutPaymentPolicy(enabledMethods: [.contanti, .pos])
        )

        #expect(recommendation == .collectPayment(amount: Money(cents: 1_000), methods: [.contanti, .pos]))
    }

    @Test func recommendationCanPreferSuspendingRestaurantBills() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Menu", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: CheckoutFixtures.customer(points: 0),
            outstanding: Money(cents: 1_000),
            isSuspended: false
        )

        let recommendation = checkoutRecommendedAction(
            for: session,
            redeemablePoints: 0,
            completionPreference: .suspendWhenPossible
        )

        #expect(recommendation == .suspend)
    }

    @Test func recommendationBlocksRetailSuspensionPreferenceWithPaymentFallback() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Prodotto", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: CheckoutFixtures.customer(points: 0),
            outstanding: Money(cents: 1_000),
            isSuspended: false
        )

        let recommendation = checkoutRecommendedAction(
            for: session,
            redeemablePoints: 0,
            scenario: .retail,
            completionPreference: .suspendWhenPossible
        )

        #expect(recommendation == .collectPayment(amount: Money(cents: 1_000), methods: [.contanti, .pos, .buonoPasto]))
    }

    @Test func recommendationPrioritizesFiscalReconciliation() {
        let emission = FiscalEmissionResult(
            kind: .scontrino,
            orderId: UUID(),
            parentDocumentId: nil,
            documentNumber: "DOC-99",
            total: Money(cents: 1_000),
            transmissionStatus: .ok,
            transmissionDetail: nil,
            rawResponse: nil,
            stampedOrder: false,
            recordedDocumentId: nil,
            registryFailureMessage: "offline"
        )
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Menu", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: nil,
            outstanding: Money(cents: 1_000),
            isSuspended: false
        )

        let recommendation = checkoutRecommendedAction(
            for: session,
            redeemablePoints: 0,
            lastFiscalEmission: emission
        )

        #expect(recommendation == .reconcile(checkoutRecoveryActions(for: emission)))
    }

    @Test func pendingFiscalReconciliationBlocksCheckoutCapabilities() {
        let emission = FiscalEmissionResult(
            kind: .scontrino,
            orderId: UUID(),
            parentDocumentId: nil,
            documentNumber: "DOC-102",
            total: Money(cents: 1_000),
            transmissionStatus: .ok,
            transmissionDetail: nil,
            rawResponse: nil,
            stampedOrder: true,
            recordedDocumentId: nil,
            registryFailureMessage: "offline"
        )
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Menu", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: CheckoutFixtures.customer(points: 100),
            outstanding: Money(cents: 1_000),
            isSuspended: false
        )

        let capabilities = checkoutCapabilities(
            for: session,
            redeemablePoints: 10,
            lastFiscalEmission: emission
        )

        #expect(!capabilities.canAttachCustomer)
        #expect(!capabilities.canRecordPayment)
        #expect(!capabilities.canRedeemPoints)
        #expect(!capabilities.canSuspend)
        #expect(!capabilities.canEmitFiscalDocument)
        #expect(capabilities.availablePaymentMethods.isEmpty)
        #expect(capabilities.disabledReasons.contains(.needsReconciliation(emission)))
    }

    @Test func theProjectionsAgreeOnOneSession() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Prodotto", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [CheckoutFixtures.payment(cents: 400, method: .contanti)],
            customer: CheckoutFixtures.customer(points: 20),
            outstanding: Money(cents: 600),
            isSuspended: false
        )

        let capabilities = checkoutCapabilities(
            for: session, redeemablePoints: 10, scenario: .retail
        )
        let registerSummary = checkoutRegisterSummary(
            for: session, lastChangeDue: Money(cents: 100)
        )

        #expect(capabilities.canTakeCash)
        #expect(!capabilities.canSuspend)
        #expect(checkoutReadinessForSettlement(session: session).issues
            == [.notFullyPaid(Money(cents: 600))])
        #expect(checkoutReadinessForSuspension(session: session, scenario: .retail).issues
            .contains(.suspendedBillsNotSupported(.retail)))
        #expect(registerSummary.cashTotal == Money(cents: 400))
        #expect(registerSummary.lastChangeDue == Money(cents: 100))
        #expect(checkoutRecommendedAction(
            for: session, capabilities: capabilities, scenario: .retail,
            lastFiscalEmission: nil, completionPreference: .settleImmediately
        ) == .redeemPoints(maxPoints: 10))
        #expect(checkoutRecoveryActions(for: nil).isEmpty)
    }

    @Test func theRecommendationHonoursTheCompletionPreference() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Menu", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [],
            customer: CheckoutFixtures.customer(points: 0),
            outstanding: Money(cents: 1_000),
            isSuspended: false
        )

        #expect(checkoutRecommendedAction(
            for: session,
            capabilities: checkoutCapabilities(for: session, redeemablePoints: 0),
            scenario: .restaurant,
            lastFiscalEmission: nil,
            completionPreference: .suspendWhenPossible
        ) == .suspend)
    }

    @Test func recoveryComesBeforeEverythingElse() {
        let emission = FiscalEmissionResult(
            kind: .scontrino,
            orderId: UUID(),
            parentDocumentId: nil,
            documentNumber: "DOC-100",
            total: Money(cents: 1_000),
            transmissionStatus: .ok,
            transmissionDetail: nil,
            rawResponse: nil,
            stampedOrder: false,
            recordedDocumentId: nil,
            registryFailureMessage: "offline"
        )
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Prodotto", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [CheckoutFixtures.payment(cents: 1_000, method: .pos)],
            customer: nil,
            outstanding: .zero,
            isSuspended: false
        )

        let capabilities = checkoutCapabilities(
            for: session, redeemablePoints: 0, lastFiscalEmission: emission
        )

        #expect(checkoutRecommendedAction(
            for: session, capabilities: capabilities, scenario: .restaurant,
            lastFiscalEmission: emission, completionPreference: .settleImmediately
        ) == .reconcile(checkoutRecoveryActions(for: emission)))
        #expect(checkoutReadinessForSettlement(session: session, lastFiscalEmission: emission).issues
            == [.needsReconciliation(emission)])
        #expect(capabilities.disabledReasons.contains(.needsReconciliation(emission)))
        #expect(!checkoutRecoveryActions(for: emission).isEmpty)
    }

    @Test func repairSuggestionsExplainRecoverableFailures() {
        let overpayment = CheckoutFailure.overpayment(
            method: .contanti,
            amount: Money(cents: 1_000),
            outstanding: Money(cents: 800)
        )
        let repository = CheckoutFailure.repository("timeout")

        #expect(checkoutRepairSuggestions(for: overpayment) == [
            .reduceTenderedAmount(method: .contanti, maximum: Money(cents: 800))
        ])
        #expect(checkoutRepairSuggestions(for: repository).first == .reloadSession)
        #expect(checkoutRepairSuggestions(for: repository).first?.isSafeToAutoAttempt == true)
    }

    @Test func repairSuggestionsFromSnapshotPreferFiscalRecovery() {
        let emission = FiscalEmissionResult(
            kind: .scontrino,
            orderId: UUID(),
            parentDocumentId: nil,
            documentNumber: "DOC-101",
            total: Money(cents: 1_000),
            transmissionStatus: .ok,
            transmissionDetail: nil,
            rawResponse: nil,
            stampedOrder: false,
            recordedDocumentId: nil,
            registryFailureMessage: "offline"
        )
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Prodotto", cents: 1_000)], covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [CheckoutFixtures.payment(cents: 1_000, method: .pos)],
            customer: nil,
            outstanding: .zero,
            isSuspended: false
        )
        #expect(checkoutRepairSuggestions(
            for: checkoutReadinessForSettlement(
                session: session, lastFiscalEmission: emission
            ).issues
        ) == [.reconcileFiscalEmission(emission, actions: checkoutRecoveryActions(for: emission))])
    }
}
