public import Observation
public import EMCore
import EMHardwareKit
import EMFiscalIT
public import EMMoney

public extension CheckoutModel {
    /// Quanto resta da incassare.
    var outstanding: Money {
        EMCheckout.outstanding(total: bill.total, payments: payments)
    }

    /// Stato immutabile della sessione corrente, utile per test, preview e diagnosi.
    var session: CheckoutSession {
        CheckoutSession(
            bill: bill,
            payments: payments,
            customer: customer,
            outstanding: outstanding,
            isSuspended: isSuspended,
            emittedFiscalKinds: emittedFiscalKinds
        )
    }

    /// I documenti fiscali già emessi per l'ordine, dal registro e dall'emissione
    /// appena conclusa in questa sessione.
    ///
    /// Le due fonti servono entrambe: il registro copre il modello ricostruito da
    /// zero su un ordine già chiuso, l'emissione in memoria copre l'istante fra la
    /// battitura sulla RT e la sua registrazione.
    var emittedFiscalKinds: Set<FiscalDocumentKind> {
        var kinds = Set(fiscalDocuments.map(\.kind))
        if let lastFiscalEmission {
            kinds.insert(lastFiscalEmission.kind)
        }
        return kinds
    }

    /// Sequenza asincrona degli snapshot di sessione osservati in modo transazionale.
    ///
    /// Usa questa API per diagnostica, test e integrazioni che devono reagire ai
    /// cambiamenti della cassa senza leggere ripetutamente proprietà isolate.
    var sessions: Observations<CheckoutSession, Never> {
        Observations { self.session }
    }

    /// Disponibilità corrente delle azioni per la sessione di checkout.
    ///
    /// Usala per pilotare pulsanti, menu, scorciatoie da tastiera e flow di
    /// recupero senza duplicare nelle viste le precondizioni del checkout.
    var capabilities: CheckoutCapabilities {
        checkoutCapabilities(
            for: session,
            redeemablePoints: redeemablePoints,
            scenario: configuration.scenario,
            paymentPolicy: configuration.paymentPolicy,
            lastFiscalEmission: lastFiscalEmission
        )
    }

    /// Checklist corrente per il saldo fiscale del conto.
    var settlementReadiness: CheckoutReadiness {
        checkoutReadinessForSettlement(session: session, lastFiscalEmission: lastFiscalEmission)
    }

    /// Checklist corrente per lasciare il conto in sospeso.
    var suspensionReadiness: CheckoutReadiness {
        checkoutReadinessForSuspension(
            session: session,
            scenario: configuration.scenario,
            lastFiscalEmission: lastFiscalEmission
        )
    }

    /// Azioni di recupero suggerite per l'ultima emissione fiscale.
    var recoveryActions: [CheckoutRecoveryAction] {
        checkoutRecoveryActions(for: lastFiscalEmission)
    }

    /// Riepilogo di quadratura della sessione corrente.
    var registerSummary: CheckoutRegisterSummary {
        checkoutRegisterSummary(for: session, lastChangeDue: lastChangeDue)
    }

    /// `true` quando l'ultimo pagamento può essere annullato prima della fiscalizzazione.
    var canVoidLastPayment: Bool {
        guard let lastPayment = payments.last else { return false }
        return checkout is any CheckoutPaymentReversalDataStore &&
            lastFiscalEmission == nil &&
            lastPayment.fiscalDocument == nil
    }

    /// `true` quando un'altra postazione sta dichiarando il controllo del conto.
    var allowsLocalCheckoutActions: Bool {
        sessionLockStatus.allowsLocalActions
    }

    /// Prossima azione consigliata per flow guidati, toolbar e shortcut.
    internal var recommendedAction: CheckoutActionRecommendation {
        checkoutRecommendedAction(
            for: session,
            redeemablePoints: redeemablePoints,
            scenario: configuration.scenario,
            paymentPolicy: configuration.paymentPolicy,
            lastFiscalEmission: lastFiscalEmission,
            completionPreference: configuration.orchestrationPolicy.completionPreference
        )
    }

    /// Suggerimenti rapidi per incassare il residuo con un metodo specifico.
    internal func tenderSuggestions(for method: PaymentMethodDB) -> [CheckoutTenderSuggestion] {
        checkoutTenderSuggestions(
            method: method,
            outstanding: outstanding,
            policy: configuration.paymentPolicy
        )
    }

    /// Snapshot operativo aggregato per UI, toolbar, dashboard e diagnostica.
    internal var operationalSnapshot: CheckoutOperationalSnapshot {
        checkoutOperationalSnapshot(
            for: session,
            redeemablePoints: redeemablePoints,
            scenario: configuration.scenario,
            paymentPolicy: configuration.paymentPolicy,
            lastFiscalEmission: lastFiscalEmission,
            lastChangeDue: lastChangeDue,
            completionPreference: configuration.orchestrationPolicy.completionPreference
        )
    }

    /// Suggerimenti di recupero per l'ultimo problema o per lo stato operativo corrente.
    var repairSuggestions: [CheckoutRepairSuggestion] {
        if let lastFailure {
            return checkoutRepairSuggestions(
                for: lastFailure,
                availableMethods: capabilities.availablePaymentMethods
            )
        }
        return checkoutRepairSuggestions(for: operationalSnapshot)
    }

    /// Suggerimenti che possono essere tentati senza effetti fiscali o monetari.
    var safeRepairSuggestions: [CheckoutRepairSuggestion] {
        repairSuggestions.filter(\.isSafeToAutoAttempt)
    }

    /// Tenta i recuperi sicuri consentiti dalla policy di orchestrazione.
    ///
    /// Oggi il recupero automatico sicuro è limitato alla ricarica della sessione.
    /// Pagamenti, sospensioni, saldi fiscali e riconciliazioni restano espliciti.
    @discardableResult
    func attemptSafeRepairs() async -> [CheckoutRepairOutcome] {
        guard configuration.orchestrationPolicy.automaticallyAttemptsSafeRepairs else { return [] }
        let suggestions = safeRepairSuggestions
        var outcomes: [CheckoutRepairOutcome] = []
        for suggestion in suggestions {
            outcomes.append(await attemptRepair(suggestion))
        }
        return outcomes
    }

    /// Attempts a repair under the checkout safety policy.
    ///
    /// Only a session reload can execute automatically in 0.1. Monetary,
    /// fiscal, loyalty-value, and destructive suggestions return `.protected`.
    func attemptRepair(
        _ suggestion: CheckoutRepairSuggestion
    ) async -> CheckoutRepairOutcome {
        guard suggestion.isSafeToAutoAttempt else {
            publish(.protectedRepairDeferred(suggestion))
            return .protected(suggestion: suggestion)
        }

        let policy = configuration.orchestrationPolicy.autoRepairPolicy
        guard policy.maximumImmediateAttempts > 0 else {
            publish(.repairExhausted(suggestion, attempts: 0))
            return .exhausted(suggestion: suggestion, attempts: 0, failure: lastFailure)
        }

        var delay = policy.initialDelay
        for attempt in 1 ... policy.maximumImmediateAttempts {
            if Task.isCancelled {
                return .cancelled(suggestion: suggestion, attempts: attempt - 1)
            }
            publish(.repairAttempted(suggestion, attempt: attempt))
            switch suggestion {
            case .reloadSession:
                await load()
            case .attachCustomer,
                 .collectOutstanding,
                 .reduceTenderedAmount,
                 .reduceDiscount,
                 .useAvailablePaymentMethods,
                 .updatePaymentPolicy,
                 .configureElectronicPayment,
                 .reconcileFiscalEmission,
                 .inspectHardware,
                 .inspectRepository,
                 .fixBillData,
                 .manualReview:
                publish(.protectedRepairDeferred(suggestion))
                return .protected(suggestion: suggestion)
            }

            if lastFailure == nil {
                publish(.repairSucceeded(suggestion, attempts: attempt))
                return .succeeded(suggestion: suggestion, attempts: attempt)
            }

            if (attempt < policy.maximumImmediateAttempts), delay != .zero {
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return .cancelled(suggestion: suggestion, attempts: attempt)
                }
                delay = min(delay * 2, policy.maximumDelay)
            }
        }

        publish(.repairExhausted(
            suggestion,
            attempts: policy.maximumImmediateAttempts
        ))
        return .exhausted(
            suggestion: suggestion,
            attempts: policy.maximumImmediateAttempts,
            failure: lastFailure
        )
    }

    /// Sequenza asincrona delle capability osservate in modo transazionale.
    var capabilityChanges: Observations<CheckoutCapabilities, Never> {
        Observations { self.capabilities }
    }

    /// Sequenza asincrona degli eventi di dominio pubblicati dal modello.
    ///
    /// Ogni elemento è il log corrente, limitato da
    /// ``CheckoutConfiguration/maximumEventLogCount``.
    var events: Observations<[CheckoutEvent], Never> {
        Observations { self.eventLog }
    }

    /// Costruisce la preview del documento che verrebbe emesso al saldo.
    ///
    /// Usa gli stessi dati e le stesse regole dell'emissione reale, richiamo del
    /// sospeso compreso: se l'anteprima non si costruisce, non si costruirebbe
    /// nemmeno il documento vero.
    func previewSettlementReceipt() throws(CheckoutFailure) -> CheckoutFiscalPreview {
        let original = try originalDocumentForSettlement()
        // Nessun rimpacchettamento: `previewSettlementFiscalReceipt` parla gia'
        // la lingua degli errori di questo modulo.
        return try previewSettlementFiscalReceipt(
            session: session,
            originalDocument: original,
            fiscalProfile: configuration.fiscalProfile
        )
    }

    /// Costruisce la preview del documento che verrebbe emesso lasciando il conto in sospeso.
    func previewSuspensionReceipt() throws(CheckoutFailure) -> CheckoutFiscalPreview {
        return try previewSuspensionFiscalReceipt(
            session: session,
            fiscalProfile: configuration.fiscalProfile
        )
    }

    /// Costruisce un preconto non fiscale per sala, cortesia o customer display.
    var courtesyBill: CheckoutCourtesyBill {
        CheckoutCourtesyBill(session: session, registerSummary: registerSummary)
    }
}
