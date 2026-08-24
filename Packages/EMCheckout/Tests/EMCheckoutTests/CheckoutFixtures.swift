import Foundation
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

/// Deterministic fiscal adapter shared by package behavior tests.
final class FakeFiscalDevice: FiscalDevice, @unchecked Sendable {
    let id = HardwareDeviceID("test-fake-fiscal")
    func status() async -> HardwareStatus { .ready }

    private(set) var receipts: [FiscalReceipt] = []

    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        receipts.append(receipt)
        return FiscalOutcome(documentNumber: "DOC-\(receipts.count)")
    }

    func dailyClose() async throws {}
    func checkHealth() async throws {}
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

    static func customer(
        name: String = "Cliente Test",
        points: Int = 0,
        card: String? = "TESSERA-TEST"
    ) -> CustomerPoints {
        .preview(name, punti: points, card: card)
    }
}
