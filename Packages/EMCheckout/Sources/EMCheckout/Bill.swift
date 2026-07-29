import Foundation
import EMCore
import EMHardwareKit

/// Una voce del conto: una riga d'ordine vista dalla cassa.
public struct BillItem: Identifiable, Sendable, Equatable {
    public let id: UUID          // order_line id
    public let name: String
    public let quantity: Int
    public let unitPrice: Money
    public let vatRate: Double
    public var total: Money { Money(cents: unitPrice.cents * quantity) }
}

/// Il conto di un ordine: le sue righe e il totale.
public struct Bill: Sendable, Equatable {
    public let lines: [BillItem]
    public init(lines: [OrderLine]) {
        self.lines = lines.map {
            BillItem(id: $0.id, name: $0.itemName, quantity: $0.quantity,
                     unitPrice: Money(cents: $0.unitPriceCents), vatRate: $0.vatRate)
        }
    }
    public var total: Money { lines.reduce(Money.zero) { $0 + $1.total } }
}

/// Quanto resta da incassare: totale meno i pagamenti già registrati.
public func outstanding(total: Money, payments: [Payment]) -> Money {
    total - payments.reduce(Money.zero) { $0 + Money(cents: $1.amountCents) }
}

/// Il subtotale delle righe selezionate (split "per consumazione").
public func subtotal(of lineIDs: Set<UUID>, in bill: Bill) -> Money {
    bill.lines.filter { lineIDs.contains($0.id) }.reduce(Money.zero) { $0 + $1.total }
}
