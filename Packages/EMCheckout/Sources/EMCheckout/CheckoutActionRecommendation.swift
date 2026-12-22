public import EMMoney

/// Preferenza operativa usata per scegliere la prossima azione consigliata.
///
/// Le casse da banco e retail tendono a chiudere immediatamente; i ristoranti
/// possono invece preferire la sospensione quando il cliente è già agganciato.
public enum CheckoutCompletionPreference: Sendable, Equatable {
    /// Suggerisce il saldo appena il conto è coperto.
    case settleImmediately

    /// Suggerisce la sospensione quando lo scenario e il cliente la permettono.
    case suspendWhenPossible

}

/// Prossima azione operativa consigliata per una sessione di checkout.
///
/// Il valore è pensato per flow guidati, toolbar, shortcut e integrazioni POS che
/// vogliono sapere quale azione proporre senza duplicare readiness e capability.
public enum CheckoutActionRecommendation: Sendable, Equatable {
    /// Non ci sono dati caricati o il conto è già in uno stato terminale.
    case noAction

    /// Serve incassare il residuo con uno dei metodi disponibili.
    case collectPayment(amount: Money, methods: [CheckoutPaymentMethod])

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

    /// Un pagamento con carta ha un esito incerto e va verificato.
    case verifyTerminalPayment(CheckoutTerminalAttempt)

    /// Nessuna azione è eseguibile; i motivi sono esposti per UI e diagnostica.
    case blocked([CheckoutBlocker])

}

/// Calcola la prossima azione consigliata da uno snapshot immutabile di checkout.
///
/// - Parameters:
///   - session: Sessione da valutare.
///   - redeemablePoints: Punti loyalty riscattabili nella sessione.
///   - scenario: Contesto operativo della cassa.
///   - paymentPolicy: Policy dei pagamenti applicata dalla cassa.
///   - lastFiscalEmission: Ultima emissione fiscale, se richiede recovery.
    ///   - hasFiscalDevice: Se la cassa ha un registratore fiscale configurato.
///   - completionPreference: Preferenza del flow quando sono possibili più chiusure.
/// - Returns: Una raccomandazione primaria pronta per UI, shortcut e flow custom.
public func checkoutRecommendedAction(
    for session: CheckoutSession,
    redeemablePoints: Int,
    scenario: CheckoutScenario = .restaurant,
    paymentPolicy: CheckoutPaymentPolicy = .standard,
    lastFiscalEmission: FiscalEmissionResult? = nil,
    hasFiscalDevice: Bool = true,
    completionPreference: CheckoutCompletionPreference = .settleImmediately
) -> CheckoutActionRecommendation {
    checkoutRecommendedAction(
        for: session,
        capabilities: checkoutCapabilities(
            for: session,
            redeemablePoints: redeemablePoints,
            scenario: scenario,
            paymentPolicy: paymentPolicy,
            lastFiscalEmission: lastFiscalEmission,
            hasFiscalDevice: hasFiscalDevice
        ),
        scenario: scenario,
        lastFiscalEmission: lastFiscalEmission,
        completionPreference: completionPreference
    )
}

/// Come sopra, ma riusando capability già calcolate.
///
/// Chi ha in mano uno snapshot ha già pagato quel calcolo: rifarlo qui dentro
/// significa ricostruire sessione, residuo ed elenco dei motivi di blocco per
/// nulla.
func checkoutRecommendedAction(
    for session: CheckoutSession,
    capabilities: CheckoutCapabilities,
    scenario: CheckoutScenario,
    lastFiscalEmission: FiscalEmissionResult?,
    completionPreference: CheckoutCompletionPreference
) -> CheckoutActionRecommendation {
    if let lastFiscalEmission, lastFiscalEmission.needsReconciliation {
        return .reconcile(checkoutRecoveryActions(for: lastFiscalEmission))
    }

    if let attempt = session.pendingTerminalPayment {
        return .verifyTerminalPayment(attempt)
    }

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

    let methods = capabilities.availablePaymentMethods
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
