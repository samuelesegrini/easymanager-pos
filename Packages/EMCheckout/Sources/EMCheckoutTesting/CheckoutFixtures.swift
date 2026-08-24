internal import Foundation
public import EMCheckout
public import EMMoney
internal import EMOrderTaking

/// Dati deterministici per mostrare la cassa in preview e nella documentazione.
public struct CheckoutPreviewFixture: Sendable, Equatable {
    public let title: String
    public let bill: Bill
    public let payments: [Payment]
    public let note: String?

    public init(title: String, bill: Bill, payments: [Payment] = [], note: String? = nil) {
        self.title = title
        self.bill = bill
        self.payments = payments
        self.note = note
    }

    /// Residuo calcolato dagli stessi helper usati dal modello reale.
    public var outstanding: Money {
        EMCheckout.outstanding(total: bill.total, payments: payments)
    }

    /// Conto aperto con coperto, righe cucina/bar e nessun pagamento registrato.
    public static let openTable = CheckoutPreviewFixture(
        title: "Tavolo 12",
        bill: Bill(
            lines: [
                orderLine("Margherita", cents: 800, quantity: 2, department: "pizzeria", id: stableUUID("000000000101")),
                orderLine("Acqua naturale", cents: 250, quantity: 1, department: "bar", vatRate: 22.00, id: stableUUID("000000000102")),
                orderLine("Tiramisù", cents: 600, quantity: 1, department: "cucina", id: stableUUID("000000000103")),
            ],
            covers: 2,
            coverChargeCents: 250,
            discountCents: 0
        ),
        note: "Conto dimostrativo senza Supabase, RT o POS reali."
    )

    /// Conto quasi saldato, utile per documentare stati intermedi.
    public static let partiallyPaid = CheckoutPreviewFixture(
        title: "Tavolo 7",
        bill: Bill(
            lines: [
                orderLine("Risotto", cents: 1200, quantity: 2, department: "cucina", id: stableUUID("000000000111")),
                orderLine("Calice vino", cents: 500, quantity: 2, department: "bar", vatRate: 22.00, id: stableUUID("000000000112")),
            ],
            covers: 2,
            coverChargeCents: 250,
            discountCents: 0
        ),
        payments: [
            payment(cents: 1500, method: .contanti, id: stableUUID("000000000201")),
            payment(cents: 800, method: .pos, id: stableUUID("000000000202")),
        ],
        note: "Esempio con pagamenti misti già registrati."
    )

    /// Conto saldato, usato per mostrare l'azione finale senza leggere Supabase.
    public static let settled = CheckoutPreviewFixture(
        title: "Tavolo 12",
        bill: openTable.bill,
        payments: [
            payment(cents: openTable.bill.total.cents, method: .contanti, id: stableUUID("000000000203")),
        ],
        note: "Esempio pronto per battere il documento fiscale."
    )

    private static func orderLine(
        _ name: String,
        cents: Int,
        quantity: Int,
        department: String,
        vatRate: Double = 10.00,
        id: UUID,
        orderId: UUID = stableUUID("000000000001")
    ) -> OrderLine {
        OrderLine(
            id: id,
            orderId: orderId,
            menuItemId: id,
            itemName: name,
            unitPriceCents: cents,
            department: department,
            vatRate: vatRate,
            quantity: quantity,
            variants: [],
            note: nil,
            course: 1,
            status: .inviata,
            createdAt: Date(timeIntervalSince1970: 1)
        )
    }

    private static func payment(cents: Int, method: CheckoutPaymentMethod, id: UUID) -> Payment {
        Payment(
            id: id,
            orderId: stableUUID("000000000001"),
            method: method,
            amountCents: cents,
            posReference: method == .pos ? "POS-PREVIEW" : nil,
            fiscalDocument: nil,
            customerId: nil,
            staffId: nil,
            createdAt: Date(timeIntervalSince1970: 2)
        )
    }

    private static func stableUUID(_ suffix: String) -> UUID {
        // Stable IDs keep DocC screenshots and canvas reloads visually comparable.
        UUID(uuidString: "00000000-0000-0000-0000-\(suffix)") ?? UUID()
    }
}
