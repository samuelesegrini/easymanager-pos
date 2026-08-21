public import Observation
public import EMCore

/// The canonical phase of a checkout flow.
///
/// Host apps can use this state to drive shells, toolbars, telemetry, recovery
/// banners, and navigation without reimplementing checkout rules.
public enum CheckoutPhase: Sendable, Equatable {
    case idle
    case loading
    case ready
    case partiallyPaid(outstanding: Money)
    case fullyPaidNotFiscalized
    case fiscalEmissionPending(FiscalDocumentKind)
    case settled(FiscalEmissionResult)
    case suspended(FiscalEmissionResult)
    case needsReconciliation(FiscalEmissionResult)
    case failed(CheckoutFailure)
}

/// A user or system operation performed during checkout.
public enum CheckoutOperation: Sendable, Equatable {
    case load
    case attachCustomer
    case attachCard
    case redeemPoints
    case recordPayment(PaymentMethodDB)
    case electronicPayment
    case settle
    case suspend
}

/// A compact audit event emitted by ``CheckoutModel``.
///
/// The event log is intentionally domain-level: it exposes useful integration
/// signals without leaking repository, POS, or RT implementation details.
public enum CheckoutEvent: Sendable, Equatable {
    case operationStarted(CheckoutOperation)
    case loadSucceeded(CheckoutSession)
    case customerAttached(CustomerPoints?)
    case cardNotFound(String)
    case paymentRecorded(method: PaymentMethodDB, amount: Money, session: CheckoutSession)
    case fiscalEmissionStarted(FiscalDocumentKind)
    case fiscalEmissionSucceeded(FiscalEmissionResult)
    case reconciliationRequired(FiscalEmissionResult)
    case operationFailed(operation: CheckoutOperation, failure: CheckoutFailure)
    case phaseChanged(CheckoutPhase)
}

nonisolated public func checkoutPhase(
    for session: CheckoutSession,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutPhase {
    if let lastFiscalEmission {
        return lastFiscalEmission.needsReconciliation
            ? .needsReconciliation(lastFiscalEmission)
            : .settled(lastFiscalEmission)
    }

    if session.isSuspended {
        return .ready
    }

    if session.outstanding <= .zero {
        return .fullyPaidNotFiscalized
    }

    if session.payments.isEmpty {
        return .ready
    }

    return .partiallyPaid(outstanding: session.outstanding)
}
