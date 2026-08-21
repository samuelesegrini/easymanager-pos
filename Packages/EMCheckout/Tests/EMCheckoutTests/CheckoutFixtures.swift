import Foundation
import EMCore
import EMHardwareKit
@testable import EMCheckout

enum CheckoutFixtures {
    static let orderId = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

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
        Bill(lines: lines, covers: covers, coverChargeCents: coverChargeCents)
    }

    static func payment(
        cents: Int,
        method: PaymentMethodDB = .contanti,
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
}
