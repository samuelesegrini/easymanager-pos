import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import EMCheckout

private func line(_ name: String, cents: Int, qty: Int, vat: Double = 10.00) -> OrderLine {
    OrderLine(id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: name,
              unitPriceCents: cents, department: "cucina", vatRate: vat, quantity: qty,
              variants: [], note: nil, course: 1, status: .inviata, createdAt: Date())
}
private func pay(_ cents: Int, _ m: PaymentMethodDB = .contanti) -> Payment {
    Payment(id: UUID(), orderId: UUID(), method: m, amountCents: cents,
            posReference: nil, fiscalDocument: nil, customerId: nil, staffId: nil, createdAt: Date())
}

struct BillTests {
    @Test func totalsTheLines() {
        let bill = Bill(lines: [line("A", cents: 1000, qty: 2), line("B", cents: 550, qty: 1)],
                        covers: 0, coverChargeCents: 0)
        #expect(bill.total == Money(cents: 2550))
    }
    @Test func outstandingSubtractsPayments() {
        let total = Money(cents: 2550)
        #expect(outstanding(total: total, payments: [pay(1000), pay(500)]) == Money(cents: 1050))
        #expect(outstanding(total: total, payments: [pay(2550)]) == .zero)
    }
    @Test func subtotalOfSelectedLines() {
        let a = line("A", cents: 1000, qty: 2), b = line("B", cents: 550, qty: 1)
        let bill = Bill(lines: [a, b], covers: 0, coverChargeCents: 0)
        #expect(subtotal(of: [a.id], in: bill) == Money(cents: 2000))
        #expect(subtotal(of: [a.id, b.id], in: bill) == Money(cents: 2550))
    }

    @Test func validateRejectsNegativeCoverData() {
        let bill = Bill(lines: [line("A", cents: 1000, qty: 1)], covers: -1, coverChargeCents: -250)
        #expect(throws: CheckoutInputError.invalidBill([
            .negativeCovers(-1),
            .negativeCoverChargeCents(-250),
        ])) {
            try bill.validate()
        }
    }

    @Test func validateRejectsImportedInvalidLines() {
        let freeLine = line("A", cents: 0, qty: 0)
        let refundLine = line("B", cents: -100, qty: 1, vat: -1)
        let bill = Bill(lines: [freeLine, refundLine], covers: 0, coverChargeCents: 0)

        #expect(throws: CheckoutInputError.invalidBill([
            .invalidLineQuantity(id: freeLine.id, quantity: 0),
            .negativeLineUnitPrice(id: refundLine.id, cents: -100),
            .negativeLineVatRate(id: refundLine.id, vatRate: -1),
        ])) {
            try bill.validate()
        }
    }

    @Test func validatedBillWrapsValidBill() throws {
        let bill = Bill(lines: [line("A", cents: 1000, qty: 1)], covers: 1, coverChargeCents: 250)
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

    @Test func validatedSplitRejectsInvalidWaysWithoutTrapping() {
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

    @Test func customFiscalProfileMapsVatAndCoverChargeDepartments() {
        let profile = FiscalProfile(
            departmentMap: FiscalDepartmentMap(departmentsByVatRate: [10.00: 8, 22.00: 9], defaultDepartment: 7),
            coverChargeVatRate: 22.00
        )
        let bill = Bill(lines: [line("Margherita", cents: 800, qty: 1, vat: 10.00)],
                        covers: 1, coverChargeCents: 250)
        let receipt = buildFiscalReceipt(bill: bill, payments: [pay(1050, .pos)], fiscalProfile: profile)

        #expect(fiscalDepartment(forVat: 5.00, profile: profile) == 7)
        #expect(receipt.lines.map(\.department) == [8, 9])
    }

    @Test func buildsReceiptFromBillAndPayments() {
        let bill = Bill(lines: [line("Margherita", cents: 800, qty: 2, vat: 10.00)],
                        covers: 0, coverChargeCents: 0)
        let receipt = buildFiscalReceipt(bill: bill, payments: [pay(1600, .pos)])
        #expect(receipt.total == Money(cents: 1600))
        #expect(receipt.lines.first?.department == 2)
        #expect(receipt.payments == [FiscalReceipt.Payment(method: .elettronico, amount: Money(cents: 1600))])
    }

    @Test func balancedReceiptRejectsPaymentMismatch() {
        let bill = Bill(lines: [line("Margherita", cents: 800, qty: 2, vat: 10.00)],
                        covers: 0, coverChargeCents: 0)
        #expect(throws: FiscalReceiptValidationError.unbalancedReceipt(
            expected: Money(cents: 1600),
            actual: Money(cents: 1500)
        )) {
            _ = try buildBalancedFiscalReceipt(bill: bill, payments: [pay(1500, .pos)])
        }
    }

    @Test func balancedReceiptAllowsSuspendedUnpaidAmount() throws {
        let bill = Bill(lines: [line("Margherita", cents: 800, qty: 2, vat: 10.00)],
                        covers: 0, coverChargeCents: 0)
        let receipt = try buildBalancedFiscalReceipt(bill: bill, payments: [], unpaid: Money(cents: 1600))
        #expect(receipt.payments == [FiscalReceipt.Payment(method: .nonRiscosso, amount: Money(cents: 1600))])
    }
}
