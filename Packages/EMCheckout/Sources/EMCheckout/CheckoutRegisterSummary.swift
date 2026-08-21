public import EMCore
public import EMHardwareKit

/// Register-facing totals for the current checkout session.
///
/// This summary is intentionally independent from the UI. Apps can use it to render
/// a cash-desk panel, reconcile a shift, print operator reports, or drive hardware
/// integrations without duplicating payment aggregation logic.
public struct CheckoutRegisterSummary: Sendable, Equatable {
    /// Total value of the bill being checked out.
    public let billTotal: Money

    /// Total amount already collected across all payment methods.
    public let paidTotal: Money

    /// Remaining amount still due after collected payments.
    public let outstanding: Money

    /// Collected totals grouped by payment method.
    public let totalsByMethod: [PaymentMethodDB: Money]

    /// Change due from the last accepted cash overpayment.
    public let lastChangeDue: Money

    /// Total collected in cash.
    nonisolated public var cashTotal: Money { total(for: .cash) }

    /// Total collected electronically.
    nonisolated public var electronicTotal: Money { total(for: .card) }

    /// Total collected through vouchers.
    nonisolated public var voucherTotal: Money { total(for: .voucher) }

    /// Total collected through methods outside the standard cash/card/voucher set.
    nonisolated public var otherTotal: Money { total(for: .other) }

    /// Creates a register summary from pre-aggregated values.
    public init(
        billTotal: Money,
        paidTotal: Money,
        outstanding: Money,
        totalsByMethod: [PaymentMethodDB: Money],
        lastChangeDue: Money = .zero
    ) {
        self.billTotal = billTotal
        self.paidTotal = paidTotal
        self.outstanding = outstanding
        self.totalsByMethod = totalsByMethod
        self.lastChangeDue = lastChangeDue
    }

    /// Returns the collected total for a specific payment method.
    nonisolated public func total(for method: PaymentMethodDB) -> Money {
        totalsByMethod[method] ?? .zero
    }
}

/// Builds register-facing totals for a checkout session.
///
/// - Parameters:
///   - session: Current checkout session to summarize.
///   - lastChangeDue: Change due from the most recent cash payment, if any.
/// - Returns: A method-grouped summary suitable for UI panels and reconciliation flows.
public func checkoutRegisterSummary(
    for session: CheckoutSession,
    lastChangeDue: Money = .zero
) -> CheckoutRegisterSummary {
    let totals = session.payments.reduce(into: [PaymentMethodDB: Money]()) { partialResult, payment in
        partialResult[payment.method, default: .zero] += payment.amount
    }

    return CheckoutRegisterSummary(
        billTotal: session.total,
        paidTotal: session.paid,
        outstanding: session.outstanding,
        totalsByMethod: totals,
        lastChangeDue: lastChangeDue
    )
}
