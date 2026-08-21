import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import EMCheckout

struct CheckoutReadinessTests {
    @Test func settlementReadinessReportsOutstandingAmount() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0),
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
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0),
            payments: [CheckoutFixtures.payment(cents: 800, method: .contanti)],
            customer: nil,
            outstanding: .zero,
            isSuspended: false
        )

        let readiness = checkoutReadinessForSuspension(session: session)

        #expect(!readiness.isReady)
        #expect(readiness.issues == [.missingCustomerForSuspension, .nothingToSuspend])
    }

    @Test func settlementPreviewUsesBalancedFiscalReceipt() throws {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0),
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
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)], covers: 0, coverChargeCents: 0),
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
}
