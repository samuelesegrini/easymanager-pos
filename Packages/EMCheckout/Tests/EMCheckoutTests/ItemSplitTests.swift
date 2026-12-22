import EMMoney
import EMOrderTaking
import Foundation
import Testing
@testable import EMCheckout

@Suite("Conto diviso per piatti")
struct ItemSplitTests {
    private func line(_ name: String, _ cents: Int, _ quantity: Int = 1) -> OrderLine {
        OrderLine(id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: name,
                  unitPriceCents: cents, department: "cucina", vatRate: 10,
                  quantity: quantity, variants: [], note: nil, course: 1,
                  status: .servita, createdAt: Date(timeIntervalSince1970: 0))
    }

    private func bill(discount: Int = 0) -> Bill {
        Bill(lines: [line("Birra", 500, 2), line("Pizza", 900)],
             covers: 2, coverChargeCents: 200, discountCents: discount)
    }

    @Test("Una riga da due si divide in due pezzi, col suo coperto")
    func dividesQuantity() {
        let bill = bill()
        var split = ItemSplit()
        split.select(1, of: bill.lines[0])
        split.selectCovers(1, in: bill)
        #expect(split.amount(in: bill, outstanding: bill.total) == Money(cents: 700))
    }

    @Test("Un piatto pagato non si può scegliere di nuovo")
    func paidItemsLeave() {
        let bill = bill()
        var split = ItemSplit()
        split.select(1, of: bill.lines[0])
        split.markPaid(in: bill)
        #expect(split.remaining(bill.lines[0]) == 1)
        #expect(split.selection(bill.lines[0]) == 0)
        split.select(2, of: bill.lines[0])
        #expect(split.selection(bill.lines[0]) == 1)
    }

    @Test("Annullato il pagamento, i piatti tornano da pagare")
    func undo() {
        let bill = bill()
        var split = ItemSplit()
        split.select(2, of: bill.lines[0])
        split.markPaid(in: bill)
        split.undoLastPaid()
        #expect(split.remaining(bill.lines[0]) == 2)
    }

    @Test("Con qualunque sconto le quote sommano al dovuto", arguments: [0, 1, 333, 1000, 2299, 2300])
    func sharesAddUp(discount: Int) {
        let bill = bill(discount: discount)
        var split = ItemSplit()
        var outstanding = bill.total
        let steps: [(inout ItemSplit) -> Void] = [
            { $0.select(1, of: bill.lines[0]); $0.selectCovers(1, in: bill) },
            { $0.select(1, of: bill.lines[1]) },
            { $0.select(1, of: bill.lines[0]); $0.selectCovers(1, in: bill) },
        ]
        for step in steps {
            step(&split)
            outstanding = outstanding - split.amount(in: bill, outstanding: outstanding)
            split.markPaid(in: bill)
        }
        #expect(outstanding == .zero)
    }

    @Test("Non chiede mai più del residuo")
    func capped() {
        let bill = bill()
        var split = ItemSplit()
        split.select(1, of: bill.lines[1])
        #expect(split.amount(in: bill, outstanding: Money(cents: 300)) == Money(cents: 300))
    }

    @Test("Senza scelta non si paga niente")
    func empty() {
        #expect(ItemSplit().amount(in: bill(), outstanding: Money(cents: 2300)) == .zero)
    }

    @Test("Una riga stornata nel frattempo stringe la scelta")
    func shrunkBill() {
        let beer = line("Birra", 500, 2)
        let before = Bill(lines: [beer], covers: 0, coverChargeCents: 0, discountCents: 0)
        var split = ItemSplit()
        split.select(2, of: before.lines[0])
        let reduced = OrderLine(id: beer.id, orderId: beer.orderId, menuItemId: beer.menuItemId,
                                itemName: "Birra", unitPriceCents: 500, department: "cucina",
                                vatRate: 10, quantity: 1, variants: [], note: nil, course: 1,
                                status: .servita, createdAt: beer.createdAt)
        let after = Bill(lines: [reduced], covers: 0, coverChargeCents: 0, discountCents: 0)
        #expect(split.amount(in: after, outstanding: after.total) == Money(cents: 500))
    }
}
