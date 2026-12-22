import Foundation
import Testing
import EMMoney
import EMOrderTaking
@testable import EMCheckout

@Suite("Quanto si può rendere")
struct CheckoutRefundPlanTests {
    private func bill(
        _ lines: [(cents: Int, quantity: Int, vat: Double)], covers: Int = 0, discount: Int = 0
    ) -> Bill {
        Bill(
            lines: lines.enumerated().map { index, line in
                OrderLine(
                    id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: "Piatto \(index)",
                    unitPriceCents: line.cents, department: "cucina", vatRate: line.vat,
                    quantity: line.quantity, variants: [], note: nil, course: 1, status: .servita,
                    createdAt: Date(timeIntervalSince1970: 0)
                )
            },
            covers: covers, coverChargeCents: 250, discountCents: discount
        )
    }

    private func refund(_ plan: CheckoutRefundPlan, _ quantities: [UUID: Int]) throws -> CheckoutFiscalRefund {
        try plan.refund(of: quantities, originalDocumentNumber: "1", originalDate: Date(timeIntervalSince1970: 0))
    }

    @Test("Un pezzo alla volta o tutto insieme, torna lo scontrino al centesimo", arguments: [
        0, 1, 99, 500, 1_234, 3_333, 999_999,
    ])
    func partialRefundsAddUpToTheReceipt(discount: Int) throws {
        let bill = bill([(333, 3, 10), (1_250, 2, 10), (777, 5, 22), (99, 1, 4)], covers: 3, discount: discount)
        let receipt = try buildFiscalReceipt(bill: bill, payments: [])

        let whole = CheckoutRefundPlan(bill: bill)
        let all = try refund(whole, Dictionary(uniqueKeysWithValues: whole.items.map { ($0.id, $0.quantity) }))
        #expect(all.total == bill.total)
        if bill.total > .zero {
            #expect(checkoutVATBreakdown(of: all.lines) == checkoutVATBreakdown(of: receipt.lines))
        }

        var returned: [CheckoutRefundedItem] = []
        var total = Money.zero
        for item in whole.items {
            for _ in 0..<item.quantity {
                let plan = CheckoutRefundPlan(bill: bill, refunded: returned)
                total = addMoney(total, plan.total(of: [item.id: 1]))
                returned.append(CheckoutRefundedItem(id: item.id, quantity: 1))
            }
        }
        #expect(total == bill.total)
        #expect(CheckoutRefundPlan(bill: bill, refunded: returned).items.allSatisfy { $0.refundable == 0 })
    }

    @Test("Oltre quello che resta non si rende")
    func neverMoreThanWhatIsLeft() throws {
        let bill = bill([(1_000, 2, 10)])
        let line = bill.lines[0].id
        let plan = CheckoutRefundPlan(bill: bill, refunded: [CheckoutRefundedItem(id: line, quantity: 1)])

        let result = try refund(plan, [line: 5])
        #expect(result.total == Money(cents: 1_000))
        #expect(result.items == [CheckoutRefundedItem(id: line, quantity: 1)])
        #expect(plan.total(of: [line: -1]) == .zero)
    }

    @Test("Un importo che non si divide porta la quantità nella descrizione")
    func anIndivisibleAmountKeepsItsTotal() throws {
        let bill = bill([(500, 3, 10)], discount: 100)
        let plan = CheckoutRefundPlan(bill: bill)

        let line = try #require(try refund(plan, [bill.lines[0].id: 3]).lines.first)
        #expect(line.quantity == 1)
        #expect(line.description == "3 x Piatto 0")
        #expect(line.total == Money(cents: 1_400))
    }
}
