import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

struct BillTests {
    @Test func totalsTheLines() {
        let bill = Bill(lines: [
            CheckoutFixtures.orderLine("A", cents: 1000, quantity: 2),
            CheckoutFixtures.orderLine("B", cents: 550, quantity: 1),
        ],
                        covers: 0, coverChargeCents: 0, discountCents: 0)
        #expect(bill.total == Money(cents: 2550))
    }
    @Test func outstandingSubtractsPayments() {
        let total = Money(cents: 2550)
        #expect(outstanding(total: total, payments: [
            CheckoutFixtures.payment(cents: 1000),
            CheckoutFixtures.payment(cents: 500),
        ]) == Money(cents: 1050))
        #expect(outstanding(total: total, payments: [CheckoutFixtures.payment(cents: 2550)]) == .zero)
    }
    @Test func subtotalOfSelectedLines() {
        let a = CheckoutFixtures.orderLine("A", cents: 1000, quantity: 2)
        let b = CheckoutFixtures.orderLine("B", cents: 550, quantity: 1)
        let bill = Bill(lines: [a, b], covers: 0, coverChargeCents: 0, discountCents: 0)
        #expect(subtotal(of: [a.id], in: bill) == Money(cents: 2000))
        #expect(subtotal(of: [a.id, b.id], in: bill) == Money(cents: 2550))
    }

    @Test func validateRejectsNegativeCoverData() throws {
        let bill = Bill(lines: [CheckoutFixtures.orderLine("A", cents: 1000)], covers: -1, coverChargeCents: -250, discountCents: 0)
        #expect(throws: CheckoutInputError.invalidBill([
            .negativeCovers(-1),
            .negativeCoverChargeCents(-250),
        ])) {
            try bill.validate()
        }
    }

    @Test func validateRejectsImportedInvalidLines() throws {
        let freeLine = CheckoutFixtures.orderLine("A", cents: 0, quantity: 0)
        let refundLine = CheckoutFixtures.orderLine("B", cents: -100, vatRate: -1)
        let bill = Bill(lines: [freeLine, refundLine], covers: 0, coverChargeCents: 0, discountCents: 0)

        #expect(throws: CheckoutInputError.invalidBill([
            .invalidLineQuantity(id: freeLine.id, quantity: 0),
            .negativeLineUnitPrice(id: refundLine.id, cents: -100),
            .negativeLineVatRate(id: refundLine.id, vatRate: -1),
        ])) {
            try bill.validate()
        }
    }

    @Test func validatedBillWrapsValidBill() throws {
        let bill = Bill(lines: [CheckoutFixtures.orderLine("A", cents: 1000)], covers: 1, coverChargeCents: 250, discountCents: 0)
        let validated = try bill.validated()
        #expect(validated.bill == bill)
    }
}

struct SplitTests {
    @Test func splitsEquallyAndDistributesRemainderExactly() {
        let parts = splitEqually(Money(cents: 1000), ways: 3)
        #expect(parts == [Money(cents: 334), Money(cents: 333), Money(cents: 333)])
        #expect(parts.reduce(Money.zero, +) == Money(cents: 1000))   // niente centesimo perso
    }
    @Test func splitByOneIsTheWholeAmount() {
        #expect(splitEqually(Money(cents: 777), ways: 1) == [Money(cents: 777)])
    }

    @Test func validatedSplitRejectsInvalidWaysWithoutTrapping() throws {
        #expect(throws: CheckoutInputError.invalidSplitWays(0)) {
            _ = try validatedSplitEqually(Money(cents: 777), ways: 0)
        }
    }

}

struct FiscalTests {
    @Test func mapsVatToDepartmentAndMethods() {
        #expect(fiscalDepartment(forVat: 10.00) == 2)
        #expect(fiscalDepartment(forVat: 22.00) == 3)
        #expect(fiscalMethod(.contanti) == .contanti)
        #expect(fiscalMethod(.pos) == .elettronico)
        #expect(fiscalMethod(.altro) == .nonRiscosso)
    }

    @Test func customFiscalProfileMapsVatAndCoverChargeDepartments() throws {
        let profile = FiscalProfile(
            departmentMap: FiscalDepartmentMap(departmentsByVatRate: [10.00: 8, 22.00: 9], defaultDepartment: 7),
            coverChargeVatRate: 22.00
        )
        let bill = Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, vatRate: 10.00)],
                        covers: 1, coverChargeCents: 250, discountCents: 0)
        let receipt = try buildFiscalReceipt(
            bill: bill,
            payments: [CheckoutFixtures.payment(cents: 1050, method: .pos)],
            fiscalProfile: profile
        )

        #expect(fiscalDepartment(forVat: 5.00, profile: profile) == 7)
        #expect(receipt.lines.map(\.department) == [8, 9])
    }

    @Test func checkoutConfigurationKeepsInstallationPolicyTogether() {
        let profile = FiscalProfile(
            departmentMap: FiscalDepartmentMap(departmentsByVatRate: [10.00: 4], defaultDepartment: 6),
            coverChargeVatRate: 10.00
        )
        let configuration = CheckoutConfiguration(
            scenario: .retail,
            fiscalProfile: profile,
            paymentPolicy: CheckoutPaymentPolicy(enabledMethods: [.contanti]),
            orchestrationPolicy: CheckoutOrchestrationPolicy(
                completionPreference: .suspendWhenPossible,
                automaticallyAttemptsSafeRepairs: false
            ),
            maximumVoucherCount: 0,
            requiresFiscalActionConfirmation: false,
            maximumEventLogCount: 0
        )

        #expect(configuration.scenario == .retail)
        #expect(configuration.fiscalProfile == profile)
        #expect(configuration.paymentPolicy.enabledMethods == [.contanti])
        #expect(configuration.orchestrationPolicy.completionPreference == .suspendWhenPossible)
        #expect(!configuration.orchestrationPolicy.automaticallyAttemptsSafeRepairs)
        #expect(configuration.maximumVoucherCount == 1)
        #expect(!configuration.requiresFiscalActionConfirmation)
        #expect(configuration.maximumEventLogCount == 1)
        #expect(CheckoutConfiguration.standard.scenario == .restaurant)
        #expect(CheckoutConfiguration.standard.orchestrationPolicy.completionPreference == .settleImmediately)
        #expect(CheckoutConfiguration.standard.fiscalProfile == .italianRestaurant)
        #expect(CheckoutConfiguration.standard.requiresFiscalActionConfirmation)
    }

    @Test func buildsReceiptFromBillAndPayments() throws {
        let bill = Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, quantity: 2, vatRate: 10.00)],
                        covers: 0, coverChargeCents: 0, discountCents: 0)
        let receipt = try buildFiscalReceipt(bill: bill, payments: [CheckoutFixtures.payment(cents: 1600, method: .pos)])
        Attachment.record(receiptDebugSummary(receipt), named: "receipt-summary.txt")

        #expect(receipt.total == Money(cents: 1600))
        #expect(receipt.lines.first?.department == 2)
        #expect(receipt.payments == [FiscalReceipt.Payment(method: .elettronico, amount: Money(cents: 1600))])
    }

    @Test func balancedReceiptRejectsPaymentMismatch() throws {
        let bill = Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, quantity: 2, vatRate: 10.00)],
                        covers: 0, coverChargeCents: 0, discountCents: 0)
        // Il costruttore parla ora la lingua di ``CheckoutFailure``: lo squilibrio
        // resta lo stesso errore, avvolto nel tipo canonico del modulo.
        #expect(throws: CheckoutFailure.fiscal(.unbalancedReceipt(
            expected: Money(cents: 1600),
            actual: Money(cents: 1500)
        ))) {
            _ = try buildBalancedFiscalReceipt(
                bill: bill,
                payments: [CheckoutFixtures.payment(cents: 1500, method: .pos)]
            )
        }
    }

    @Test func balancedReceiptAllowsSuspendedUnpaidAmount() throws {
        let bill = Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, quantity: 2, vatRate: 10.00)],
                        covers: 0, coverChargeCents: 0, discountCents: 0)
        let receipt = try buildBalancedFiscalReceipt(bill: bill, payments: [], unpaid: Money(cents: 1600))
        Attachment.record(receiptDebugSummary(receipt), named: "suspended-receipt-summary.txt")

        #expect(receipt.payments == [FiscalReceipt.Payment(method: .nonRiscosso, amount: Money(cents: 1600))])
    }

    private func receiptDebugSummary(_ receipt: FiscalReceipt) -> String {
        let paymentTotal = receipt.payments.reduce(Money.zero) { $0 + $1.amount }
        return """
        lines: \(receipt.lines.count)
        payments: \(receipt.payments.count)
        total: \(receipt.total.formatted())
        paymentTotal: \(paymentTotal.formatted())
        hasReference: \(receipt.reference != nil)
        """
    }
}
