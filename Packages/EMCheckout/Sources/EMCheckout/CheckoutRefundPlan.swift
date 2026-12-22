public import EMMoney
public import Foundation

/// How many units of a bill item went back to the customer.
public struct CheckoutRefundedItem: Codable, Sendable, Hashable {
    /// The order line, or ``CheckoutRefundPlan/coverID`` for the cover charge.
    public let id: UUID
    public let quantity: Int

    public init(id: UUID, quantity: Int) {
        self.id = id
        self.quantity = quantity
    }
}

/// Quanto si può ancora rendere di un conto già battuto.
///
/// Si rende quello che è stato **pagato**, non il listino: lo sconto di conto si
/// ripartisce prima fra i reparti, come sullo scontrino, e poi fra le righe del
/// reparto. Rese a pezzi o tutte insieme, le quote fanno sempre il totale del
/// documento, senza un centesimo in più.
public struct CheckoutRefundPlan: Sendable, Equatable {
    /// L'identificativo del coperto, che non è una riga d'ordine.
    public static let coverID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

    public struct Item: Identifiable, Sendable, Equatable {
        public let id: UUID
        public let name: String
        public let quantity: Int
        /// Quanto è già tornato indietro con i resi precedenti.
        public let refunded: Int
        /// Quanto è stato pagato per tutta la riga, tolto lo sconto.
        public let paid: Money
        public let department: Int

        public var refundable: Int { max(quantity - refunded, 0) }

        /// Quanto si restituisce rendendone altri `count`.
        public func amount(_ count: Int) -> Money {
            let count = min(max(count, 0), refundable)
            return subtractMoney(paid(upTo: refunded + count), paid(upTo: refunded))
        }

        /// La quota delle prime `units` unità. È cumulata perché i centesimi che
        /// non si dividono escano una volta sola, con l'ultima unità resa.
        private func paid(upTo units: Int) -> Money {
            guard quantity > 0 else { return .zero }
            let units = min(max(units, 0), quantity)
            return Money(cents: quantity.dividingFullWidth(
                paid.cents.multipliedFullWidth(by: units)).quotient)
        }
    }

    public let items: [Item]

    /// - Parameters:
    ///   - bill: Il conto com'è stato battuto.
    ///   - refunded: Le voci dei resi già emessi su quel documento.
    ///   - fiscalProfile: I reparti della RT e l'aliquota del coperto.
    public init(
        bill: Bill,
        refunded: [CheckoutRefundedItem] = [],
        fiscalProfile: FiscalProfile = .italianRestaurant
    ) {
        var sold = bill.lines.map {
            (id: $0.id, name: $0.name, quantity: $0.quantity, total: $0.total,
             department: fiscalDepartment(forVat: $0.vatRate, profile: fiscalProfile))
        }
        if bill.coverCharge > .zero {
            sold.append((
                Self.coverID, "Coperto", bill.covers, bill.coverCharge,
                fiscalDepartment(forVat: fiscalProfile.coverChargeVatRate, profile: fiscalProfile)
            ))
        }

        let groups = Dictionary(grouping: sold.indices) { sold[$0].department }
            .sorted { $0.key < $1.key }
        let shares = distributeDiscount(bill.discount, over: groups.map { group in
            group.value.reduce(.zero) { addMoney($0, sold[$1].total) }
        })
        var discounts = Array(repeating: Money.zero, count: sold.count)
        for (group, share) in zip(groups, shares) {
            let quotas = distributeDiscount(share, over: group.value.map { sold[$0].total })
            for (index, quota) in zip(group.value, quotas) { discounts[index] = quota }
        }

        let returned = Dictionary(refunded.map { ($0.id, $0.quantity) }, uniquingKeysWith: +)
        items = zip(sold, discounts).map { line, discount in
            Item(id: line.id, name: line.name, quantity: line.quantity,
                 refunded: returned[line.id] ?? 0,
                 paid: subtractMoney(line.total, discount), department: line.department)
        }
    }

    /// Quanto si restituisce per le quantità scelte.
    public func total(of quantities: [UUID: Int]) -> Money {
        items.reduce(.zero) { addMoney($0, $1.amount(quantities[$1.id] ?? 0)) }
    }

    /// Il reso da battere per le quantità scelte; senza righe quando non c'è
    /// niente da restituire.
    public func refund(
        of quantities: [UUID: Int],
        originalDocumentNumber: String,
        originalDate: Date
    ) throws(CheckoutFiscalValidationFailure) -> CheckoutFiscalRefund {
        var lines: [CheckoutFiscalReceipt.Line] = []
        var returned: [CheckoutRefundedItem] = []
        for item in items {
            let count = min(quantities[item.id] ?? 0, item.refundable)
            let amount = item.amount(count)
            guard count > 0, amount > .zero else { continue }
            // Un importo scontato può non dividersi per la quantità: allora la
            // quantità passa nella descrizione, e il totale resta esatto.
            let divides = amount.cents.isMultiple(of: count)
            lines.append(try CheckoutFiscalReceipt.Line(
                description: divides ? item.name : "\(count) x \(item.name)",
                quantity: divides ? count : 1,
                unitPrice: divides ? Money(cents: amount.cents / count) : amount,
                department: item.department
            ))
            returned.append(CheckoutRefundedItem(id: item.id, quantity: count))
        }
        return CheckoutFiscalRefund(
            lines: lines, originalDocumentNumber: originalDocumentNumber,
            originalDate: originalDate, items: returned
        )
    }
}
