public import EMCore
public import EMHardwareKit

/// Preconto non fiscale costruito dallo stato corrente del checkout.
///
/// Non sostituisce il documento fiscale: serve per sala, cortesia, customer
/// display e conferma operatore prima dell'emissione sulla RT.
public struct CheckoutCourtesyBill: Sendable, Equatable {
    public let lines: [BillItem]
    public let covers: Int
    public let coverCharge: Money
    public let total: Money
    public let paidTotal: Money
    public let outstanding: Money
    public let payments: [Payment]
    public let customerName: String?

    nonisolated public init(session: CheckoutSession, registerSummary: CheckoutRegisterSummary) {
        self.lines = session.bill.lines
        self.covers = session.bill.covers
        self.coverCharge = session.bill.coverCharge
        self.total = session.bill.total
        self.paidTotal = registerSummary.paidTotal
        self.outstanding = registerSummary.outstanding
        self.payments = session.payments
        self.customerName = session.customer?.name
    }
}

/// Proposta di mancia separata dal totale fiscale del conto.
public struct CheckoutTipQuote: Sendable, Equatable {
    public let baseTotal: Money
    public let tip: Money
    public let grandTotal: Money

    nonisolated public init(baseTotal: Money, tip: Money) {
        self.baseTotal = baseTotal
        self.tip = max(tip, .zero)
        self.grandTotal = baseTotal + max(tip, .zero)
    }
}

/// Proposta di sconto manuale da approvare prima di persistere modifiche al conto.
public struct CheckoutManualDiscountQuote: Sendable, Equatable {
    public let baseTotal: Money
    public let discount: Money
    public let discountedTotal: Money

    nonisolated public init(baseTotal: Money, discount: Money) {
        let clampedDiscount = min(max(discount, .zero), baseTotal)
        self.baseTotal = baseTotal
        self.discount = clampedDiscount
        self.discountedTotal = baseTotal - clampedDiscount
    }
}

/// Calcola una mancia percentuale senza alterare il documento fiscale.
nonisolated public func checkoutTipQuote(baseTotal: Money, percentage: Int) -> CheckoutTipQuote {
    let clampedPercentage = max(0, percentage)
    return CheckoutTipQuote(baseTotal: baseTotal, tip: Money(cents: baseTotal.cents * clampedPercentage / 100))
}

/// Calcola uno sconto percentuale manuale da sottoporre a policy/autorizzazione esterna.
nonisolated public func checkoutDiscountQuote(baseTotal: Money, percentage: Int) -> CheckoutManualDiscountQuote {
    let clampedPercentage = max(0, percentage)
    return CheckoutManualDiscountQuote(baseTotal: baseTotal, discount: Money(cents: baseTotal.cents * clampedPercentage / 100))
}
