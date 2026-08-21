public import EMCore
public import EMHardwareKit

/// Snapshot operativo completo di una sessione di checkout.
///
/// Raggruppa i blocchi che una UI reale tende a leggere insieme: capability,
/// readiness, totali cassa, raccomandazione primaria e recovery fiscale. Serve a
/// evitare che shell, toolbar, dashboard o customer display ricostruiscano lo
/// stesso stato leggendo molte proprietà separate.
public struct CheckoutOperationalSnapshot: Sendable, Equatable {
    /// Sessione di checkout valutata.
    public let session: CheckoutSession
    /// Contesto operativo applicato alla sessione.
    public let scenario: CheckoutScenario
    /// Capability correnti della sessione.
    public let capabilities: CheckoutCapabilities
    /// Checklist per il saldo fiscale.
    public let settlementReadiness: CheckoutReadiness
    /// Checklist per lasciare il conto in sospeso.
    public let suspensionReadiness: CheckoutReadiness
    /// Totali di cassa aggregati.
    public let registerSummary: CheckoutRegisterSummary
    /// Prossima azione primaria consigliata.
    public let recommendedAction: CheckoutActionRecommendation
    /// Azioni di recupero fiscale suggerite.
    public let recoveryActions: [CheckoutRecoveryAction]

    nonisolated public init(
        session: CheckoutSession,
        scenario: CheckoutScenario,
        capabilities: CheckoutCapabilities,
        settlementReadiness: CheckoutReadiness,
        suspensionReadiness: CheckoutReadiness,
        registerSummary: CheckoutRegisterSummary,
        recommendedAction: CheckoutActionRecommendation,
        recoveryActions: [CheckoutRecoveryAction]
    ) {
        self.session = session
        self.scenario = scenario
        self.capabilities = capabilities
        self.settlementReadiness = settlementReadiness
        self.suspensionReadiness = suspensionReadiness
        self.registerSummary = registerSummary
        self.recommendedAction = recommendedAction
        self.recoveryActions = recoveryActions
    }

    nonisolated public static func == (
        lhs: CheckoutOperationalSnapshot,
        rhs: CheckoutOperationalSnapshot
    ) -> Bool {
        lhs.session == rhs.session &&
        lhs.scenario == rhs.scenario &&
        lhs.capabilities == rhs.capabilities &&
        lhs.settlementReadiness == rhs.settlementReadiness &&
        lhs.suspensionReadiness == rhs.suspensionReadiness &&
        lhs.registerSummary == rhs.registerSummary &&
        lhs.recommendedAction == rhs.recommendedAction &&
        lhs.recoveryActions == rhs.recoveryActions
    }
}

/// Costruisce uno snapshot operativo completo da una sessione immutabile.
///
/// - Parameters:
///   - session: Sessione da valutare.
///   - redeemablePoints: Punti loyalty riscattabili.
///   - scenario: Contesto operativo della cassa.
///   - paymentPolicy: Policy dei pagamenti applicata dalla cassa.
///   - lastFiscalEmission: Ultima emissione fiscale, se presente.
///   - lastChangeDue: Resto calcolato dall'ultimo pagamento in contanti.
///   - completionPreference: Preferenza del flow per la chiusura del conto.
/// - Returns: Stato operativo aggregato per UI, integrazioni e diagnostica.
nonisolated public func checkoutOperationalSnapshot(
    for session: CheckoutSession,
    redeemablePoints: Int,
    scenario: CheckoutScenario = .restaurant,
    paymentPolicy: CheckoutPaymentPolicy = .standard,
    lastFiscalEmission: FiscalEmissionResult? = nil,
    lastChangeDue: Money = .zero,
    completionPreference: CheckoutCompletionPreference = .settleImmediately
) -> CheckoutOperationalSnapshot {
    let capabilities = checkoutCapabilities(
        for: session,
        redeemablePoints: redeemablePoints,
        scenario: scenario,
        paymentPolicy: paymentPolicy,
        lastFiscalEmission: lastFiscalEmission
    )
    let recoveryActions = checkoutRecoveryActions(for: lastFiscalEmission)

    return CheckoutOperationalSnapshot(
        session: session,
        scenario: scenario,
        capabilities: capabilities,
        settlementReadiness: checkoutReadinessForSettlement(
            session: session,
            lastFiscalEmission: lastFiscalEmission
        ),
        suspensionReadiness: checkoutReadinessForSuspension(
            session: session,
            scenario: scenario,
            lastFiscalEmission: lastFiscalEmission
        ),
        registerSummary: checkoutRegisterSummary(
            for: session,
            lastChangeDue: lastChangeDue
        ),
        recommendedAction: checkoutRecommendedAction(
            for: session,
            redeemablePoints: redeemablePoints,
            scenario: scenario,
            paymentPolicy: paymentPolicy,
            lastFiscalEmission: lastFiscalEmission,
            completionPreference: completionPreference
        ),
        recoveryActions: recoveryActions
    )
}
