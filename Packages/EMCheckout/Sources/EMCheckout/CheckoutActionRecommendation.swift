public import EMCore
public import EMHardwareKit

/// Preferenza operativa usata per scegliere la prossima azione consigliata.
///
/// Le casse da banco e retail tendono a chiudere immediatamente; i ristoranti
/// possono invece preferire la sospensione quando il cliente è già agganciato.
public enum CheckoutCompletionPreference: Sendable, Equatable {
    /// Suggerisce il saldo appena il conto è coperto.
    case settleImmediately

    /// Suggerisce la sospensione quando lo scenario e il cliente la permettono.
    case suspendWhenPossible

    nonisolated public static func == (
        lhs: CheckoutCompletionPreference,
        rhs: CheckoutCompletionPreference
    ) -> Bool {
        switch (lhs, rhs) {
        case (.settleImmediately, .settleImmediately),
             (.suspendWhenPossible, .suspendWhenPossible):
            true
        default:
            false
        }
    }
}

/// Prossima azione operativa consigliata per una sessione di checkout.
///
/// Il valore è pensato per flow guidati, toolbar, shortcut e integrazioni POS che
/// vogliono sapere quale azione proporre senza duplicare readiness e capability.
public enum CheckoutActionRecommendation: Sendable, Equatable {
    /// Non ci sono dati caricati o il conto è già in uno stato terminale.
    case noAction

    /// Serve incassare il residuo con uno dei metodi disponibili.
    case collectPayment(amount: Money, methods: [PaymentMethodDB])

    /// Conviene agganciare un cliente prima di lasciare un sospeso.
    case attachCustomerForSuspension

    /// Sono disponibili punti loyalty riscattabili.
    case redeemPoints(maxPoints: Int)

    /// Il conto è coperto e può essere fiscalizzato.
    case settle

    /// Il conto può essere lasciato in sospeso sul cliente agganciato.
    case suspend

    /// Serve completare o guidare una riconciliazione fiscale.
    case reconcile([CheckoutRecoveryAction])

    /// Nessuna azione è eseguibile; i motivi sono esposti per UI e diagnostica.
    case blocked([CheckoutCapabilityReason])

    nonisolated public static func == (
        lhs: CheckoutActionRecommendation,
        rhs: CheckoutActionRecommendation
    ) -> Bool {
        switch (lhs, rhs) {
        case (.noAction, .noAction), (.settle, .settle), (.suspend, .suspend),
             (.attachCustomerForSuspension, .attachCustomerForSuspension):
            true
        case (.collectPayment(let lhsAmount, let lhsMethods), .collectPayment(let rhsAmount, let rhsMethods)):
            lhsAmount == rhsAmount && lhsMethods == rhsMethods
        case (.redeemPoints(let lhsPoints), .redeemPoints(let rhsPoints)):
            lhsPoints == rhsPoints
        case (.reconcile(let lhsActions), .reconcile(let rhsActions)):
            lhsActions == rhsActions
        case (.blocked(let lhsReasons), .blocked(let rhsReasons)):
            lhsReasons == rhsReasons
        default:
            false
        }
    }
}

/// Calcola la prossima azione consigliata da uno snapshot immutabile di checkout.
///
/// - Parameters:
///   - session: Sessione da valutare.
///   - redeemablePoints: Punti loyalty riscattabili nella sessione.
///   - scenario: Contesto operativo della cassa.
///   - paymentPolicy: Policy dei pagamenti applicata dalla cassa.
///   - lastFiscalEmission: Ultima emissione fiscale, se richiede recovery.
///   - completionPreference: Preferenza del flow quando sono possibili più chiusure.
/// - Returns: Una raccomandazione primaria pronta per UI, shortcut e flow custom.
nonisolated public func checkoutRecommendedAction(
    for session: CheckoutSession,
    redeemablePoints: Int,
    scenario: CheckoutScenario = .restaurant,
    paymentPolicy: CheckoutPaymentPolicy = .standard,
    lastFiscalEmission: FiscalEmissionResult? = nil,
    completionPreference: CheckoutCompletionPreference = .settleImmediately
) -> CheckoutActionRecommendation {
    if let lastFiscalEmission, lastFiscalEmission.needsReconciliation {
        return .reconcile(checkoutRecoveryActions(for: lastFiscalEmission))
    }

    let capabilities = checkoutCapabilities(
        for: session,
        redeemablePoints: redeemablePoints,
        scenario: scenario,
        paymentPolicy: paymentPolicy,
        lastFiscalEmission: lastFiscalEmission
    )

    if capabilities.canSettle {
        return .settle
    }

    if completionPreference == .suspendWhenPossible && capabilities.canSuspend {
        return .suspend
    }

    if completionPreference == .suspendWhenPossible &&
        capabilities.requiresCustomerForSuspension &&
        scenario.supportsSuspendedBills {
        return .attachCustomerForSuspension
    }

    if capabilities.canRedeemPoints {
        return .redeemPoints(maxPoints: capabilities.redeemablePoints)
    }

    let methods = checkoutPreferredPaymentMethods(from: capabilities)
    if !methods.isEmpty {
        return .collectPayment(amount: capabilities.outstanding, methods: methods)
    }

    if capabilities.canSuspend {
        return .suspend
    }

    if session.bill.lines.isEmpty && session.payments.isEmpty {
        return .noAction
    }

    return .blocked(capabilities.disabledReasons)
}

nonisolated private func checkoutPreferredPaymentMethods(
    from capabilities: CheckoutCapabilities
) -> [PaymentMethodDB] {
    var methods: [PaymentMethodDB] = []
    if capabilities.canTakeCash {
        methods.append(.contanti)
    }
    if capabilities.canTakeElectronic {
        methods.append(.pos)
    }
    if capabilities.canTakeVoucher {
        methods.append(.buonoPasto)
    }
    return methods
}
