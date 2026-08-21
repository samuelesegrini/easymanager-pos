public import EMHardwareKit

/// The actions currently available in a checkout session.
///
/// Use this value to enable, disable, or route UI actions without duplicating
/// checkout rules in the host app. The model recomputes it from the current
/// session and loyalty state.
public struct CheckoutCapabilities: Sendable, Equatable {
    /// Whether the cashier can attach, detach, or replace a customer.
    public let canAttachCustomer: Bool
    /// Whether the cashier can record another payment.
    public let canRecordPayment: Bool
    /// Whether loyalty points can currently be redeemed.
    public let canRedeemPoints: Bool
    /// Whether the bill can be settled with a final fiscal document.
    public let canSettle: Bool
    /// Whether the bill can be suspended against the attached customer.
    public let canSuspend: Bool
    /// Whether the next high-impact action can emit a fiscal document.
    public let canEmitFiscalDocument: Bool
    /// Whether suspension is blocked only because no customer is attached.
    public let requiresCustomerForSuspension: Bool
    /// Current unpaid amount.
    public let outstanding: Money
    /// Current maximum redeemable loyalty points.
    public let redeemablePoints: Int

    nonisolated public init(
        canAttachCustomer: Bool,
        canRecordPayment: Bool,
        canRedeemPoints: Bool,
        canSettle: Bool,
        canSuspend: Bool,
        canEmitFiscalDocument: Bool,
        requiresCustomerForSuspension: Bool,
        outstanding: Money,
        redeemablePoints: Int
    ) {
        self.canAttachCustomer = canAttachCustomer
        self.canRecordPayment = canRecordPayment
        self.canRedeemPoints = canRedeemPoints
        self.canSettle = canSettle
        self.canSuspend = canSuspend
        self.canEmitFiscalDocument = canEmitFiscalDocument
        self.requiresCustomerForSuspension = requiresCustomerForSuspension
        self.outstanding = outstanding
        self.redeemablePoints = redeemablePoints
    }
}

/// Derives checkout capabilities from an immutable session snapshot.
///
/// Use this helper in custom flows, previews, and tests that do not own a live
/// ``CheckoutModel`` instance.
nonisolated public func checkoutCapabilities(
    for session: CheckoutSession,
    redeemablePoints: Int
) -> CheckoutCapabilities {
    let hasOutstanding = session.outstanding > .zero
    let hasCustomer = session.customer != nil
    let canSuspend = hasOutstanding && hasCustomer
    let canSettle = !hasOutstanding && !session.bill.lines.isEmpty

    return CheckoutCapabilities(
        canAttachCustomer: true,
        canRecordPayment: hasOutstanding,
        canRedeemPoints: hasOutstanding && hasCustomer && redeemablePoints > 0,
        canSettle: canSettle,
        canSuspend: canSuspend,
        canEmitFiscalDocument: canSettle || canSuspend,
        requiresCustomerForSuspension: hasOutstanding && !hasCustomer,
        outstanding: session.outstanding,
        redeemablePoints: redeemablePoints
    )
}
