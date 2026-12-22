import Foundation
import EMMoney
import EMLoyalty
import EMOrderTaking
@testable import EMCheckout

/// Deterministic fiscal adapter shared by package behavior tests.
final class FakeFiscalDevice: CheckoutFiscalIssuing, @unchecked Sendable {
    private(set) var receipts: [CheckoutFiscalReceipt] = []

    func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance {
        if case .sale(let receipt) = document {
            receipts.append(receipt)
        }
        return CheckoutFiscalIssuance(documentNumber: "DOC-\(receipts.count)")
    }
}

enum CheckoutFixtures {
    static let orderId = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()

    static func orderLine(
        _ name: String = "Margherita",
        cents: Int = 800,
        quantity: Int = 1,
        vatRate: Double = 10.00,
        id: UUID = UUID(),
        orderId: UUID = Self.orderId
    ) -> OrderLine {
        OrderLine(
            id: id,
            orderId: orderId,
            menuItemId: UUID(),
            itemName: name,
            unitPriceCents: cents,
            department: "cucina",
            vatRate: vatRate,
            quantity: quantity,
            variants: [],
            note: nil,
            course: 1,
            status: .inviata,
            createdAt: Date(timeIntervalSince1970: 1)
        )
    }

    static func bill(
        lines: [OrderLine] = [orderLine()],
        covers: Int = 0,
        coverChargeCents: Int = 0
    ) -> Bill {
        Bill(lines: lines, covers: covers, coverChargeCents: coverChargeCents, discountCents: 0)
    }

    static func payment(
        cents: Int,
        method: CheckoutPaymentMethod = .contanti,
        orderId: UUID = Self.orderId
    ) -> Payment {
        Payment(
            id: UUID(),
            orderId: orderId,
            method: method,
            amountCents: cents,
            posReference: nil,
            fiscalDocument: nil,
            customerId: nil,
            staffId: nil,
            createdAt: Date(timeIntervalSince1970: 2)
        )
    }

    static func customer(
        name: String = "Cliente Test",
        points: Int = 0,
        card: String? = "TESSERA-TEST"
    ) -> CustomerPoints {
        CustomerPoints(
            customerId: UUID(), name: name, cardCode: card,
            contact: "\(name.lowercased())@example.com", punti: points
        )
    }
}

func checkoutOrder(id: UUID, covers: Int, coverChargeCents: Int) -> Order {
    Order(
        id: id, tableId: nil, channel: .sala, covers: covers,
        coverChargeCents: coverChargeCents, status: .aperto,
        openedAt: Date(timeIntervalSince1970: 0)
    )
}
