public import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
public import EMMoney
internal import EMDesignSystem

/// Suggerimento operativo per recuperare un problema di checkout.
///
/// Ogni suggerimento dichiara se puo essere automatizzato senza effetti fiscali o
/// monetari. Le app host possono eseguire automaticamente solo i suggerimenti
/// sicuri e mostrare conferma operatore per gli altri.
public enum CheckoutRepairSuggestion: Sendable, Equatable, Identifiable {
    /// Ricarica la sessione da repository per recuperare dati temporaneamente incoerenti.
    case reloadSession

    /// Aggancia un cliente prima di sospendere o riscattare punti.
    case attachCustomer

    /// Incassa l'importo residuo.
    case collectOutstanding(Money)

    /// Riduci l'importo consegnato a quello registrabile sul conto.
    case reduceTenderedAmount(method: PaymentMethodDB, maximum: Money)

    /// Riduci lo sconto entro il tetto della postazione.
    case reduceDiscount(maximum: Money)

    /// Usa uno dei metodi di pagamento ancora abilitati.
    case useAvailablePaymentMethods([PaymentMethodDB])

    /// Abilita o configura un metodo nella policy della cassa.
    case updatePaymentPolicy(PaymentMethodDB)

    /// Abilita il POS manuale o collega un terminale.
    case configureElectronicPayment

    /// Riconcilia un documento gia emesso dalla RT prima di proseguire.
    case reconcileFiscalEmission(FiscalEmissionResult, actions: [CheckoutRecoveryAction])

    /// Controlla dispositivo fiscale, POS o rete locale.
    case inspectHardware(String)

    /// Controlla persistenza, rete o backend.
    case inspectRepository(String)

    /// Correggi dati strutturali del conto prima di fiscalizzare.
    case fixBillData([BillValidationError])

    /// Nessun recupero automatico e consigliabile.
    case manualReview(String)

    /// Identificativo stabile per liste e `ForEach`.
    public var id: String {
        switch self {
        case .reloadSession:
            "reloadSession"
        case .attachCustomer:
            "attachCustomer"
        case .collectOutstanding(let amount):
            "collectOutstanding-\(amount.cents)"
        case .reduceTenderedAmount(let method, let maximum):
            "reduceTenderedAmount-\(method.rawValue)-\(maximum.cents)"
        case .reduceDiscount(let maximum):
            "reduceDiscount-\(maximum.cents)"
        case .useAvailablePaymentMethods(let methods):
            "useAvailablePaymentMethods-\(methods.map(\.rawValue).joined(separator: "-"))"
        case .updatePaymentPolicy(let method):
            "updatePaymentPolicy-\(method.rawValue)"
        case .configureElectronicPayment:
            "configureElectronicPayment"
        case .reconcileFiscalEmission(let emission, let actions):
            "reconcileFiscalEmission-\(emission.documentNumber)-\(actions.count)"
        case .inspectHardware(let message):
            "inspectHardware-\(message)"
        case .inspectRepository(let message):
            "inspectRepository-\(message)"
        case .fixBillData(let errors):
            "fixBillData-\(errors.count)"
        case .manualReview(let message):
            "manualReview-\(message)"
        }
    }

    /// `true` quando l'app puo tentare il recupero senza registrare pagamenti,
    /// modificare fiscalita o chiudere il conto.
    public var isSafeToAutoAttempt: Bool {
        switch self {
        case .reloadSession:
            true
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
            false
        }
    }

    /// Testo breve per UI operative e log.
    public var displayMessage: String {
        switch self {
        case .reloadSession:
            String(localized: "Ricarica il conto e riallinea lo stato della cassa.", bundle: .module)
        case .attachCustomer:
            String(localized: "Aggancia un cliente per continuare.", bundle: .module)
        case .collectOutstanding(let amount):
            String(localized: "Incassa ancora \(EMMoneyFormat.testo(cents: amount.cents)).", bundle: .module)
        case .reduceTenderedAmount(let method, let maximum):
            String(localized: "Riduci il pagamento \(method.rawValue) a \(EMMoneyFormat.testo(cents: maximum.cents)).", bundle: .module)
        case .reduceDiscount(let maximum):
            String(localized: "Riduci lo sconto a \(EMMoneyFormat.testo(cents: maximum.cents)).", bundle: .module)
        case .useAvailablePaymentMethods(let methods):
            String(localized: "Usa un metodo disponibile: \(methods.map(\.rawValue).joined(separator: ", ")).", bundle: .module)
        case .updatePaymentPolicy(let method):
            String(localized: "Abilita o configura il metodo \(method.rawValue) su questa cassa.", bundle: .module)
        case .configureElectronicPayment:
            String(localized: "Collega il POS o abilita la registrazione manuale autorizzata.", bundle: .module)
        case .reconcileFiscalEmission(let emission, _):
            String(localized: "Riconcilia il documento \(emission.documentNumber) prima di continuare.", bundle: .module)
        case .inspectHardware(let message):
            String(localized: "Controlla hardware: \(message).", bundle: .module)
        case .inspectRepository(let message):
            String(localized: "Controlla persistenza o rete: \(message).", bundle: .module)
        case .fixBillData:
            String(localized: "Correggi i dati del conto prima di proseguire.", bundle: .module)
        case .manualReview(let message):
            message
        }
    }

}

/// Converte un failure tipizzato in suggerimenti di recupero.
public func checkoutRepairSuggestions(
    for failure: CheckoutFailure,
    availableMethods: [PaymentMethodDB] = []
) -> [CheckoutRepairSuggestion] {
    switch failure {
    case .checkout(.notFullyPaid(let missing)):
        [.collectOutstanding(missing)]
    case .checkout(.noCustomer):
        [.attachCustomer]
    case .checkout(.emptyBill):
        [.manualReview(String(localized: "Aggiungi almeno una riga al conto prima di emettere.", bundle: .module))]
    case .checkout(.alreadySuspended):
        [.manualReview(String(localized: "Il conto è già sospeso: saldalo invece di sospenderlo di nuovo.", bundle: .module))]
    case .checkout(.noOutstandingAmount):
        [.manualReview(String(localized: "Il conto è coperto: batti il documento invece di incassare ancora.", bundle: .module))]
    case .checkout(.nothingToSuspend):
        [.manualReview(String(localized: "Il conto e gia coperto: procedi al saldo fiscale.", bundle: .module))]
    case .checkout(.suspendedBillsNotSupported):
        availableMethods.isEmpty
            ? [.manualReview(String(localized: "Chiudi la vendita con un pagamento immediato.", bundle: .module))]
            : [.useAvailablePaymentMethods(availableMethods)]
    case .checkout(.needsReconciliation(let emission)):
        [.reconcileFiscalEmission(emission, actions: checkoutRecoveryActions(for: emission))]
    case .checkout(.alreadyFiscalized(let kind)):
        [.manualReview(String(localized: "Il documento \(kind.rawValue) e' gia' stato emesso: per rettificare serve un reso.", bundle: .module))]
    case .checkout(.missingOriginalFiscalDocument):
        [.reloadSession, .manualReview(String(localized: "Cerca da Documenti lo scontrino originale del sospeso prima di saldarlo.", bundle: .module))]
    case .operationAlreadyInProgress:
        [.manualReview(String(localized: "Attendi la fine dell'operazione di cassa in corso.", bundle: .module))]
    case .fiscal:
        [.fixBillData([])]
    case .repository(let message):
        [.reloadSession, .inspectRepository(message)]
    case .mutationOutcomeUncertain(let detail):
        [.inspectRepository(detail ?? "uncertain-mutation"),
         .manualReview(String(localized: "Riconcilia lo stato autorevole prima di ripetere l'operazione.", bundle: .module))]
    case .loyalty(let message):
        [.reloadSession, .inspectRepository(message)]
    case .hardware(let message):
        [.inspectHardware(message)]
    case .validation(.invalidBill(let errors)):
        [.fixBillData(errors)]
    case .validation(.invalidSplitWays):
        [.manualReview(String(localized: "Scegli un numero di quote positivo.", bundle: .module))]
    case .overpayment(let method, _, let outstanding):
        [.reduceTenderedAmount(method: method, maximum: outstanding)]
    case .invalidPaymentAmount(let method, _):
        [.manualReview(String(localized: "Inserisci un importo positivo per \(method.rawValue).", bundle: .module))]
    case .paymentMethodDisabled(let method):
        [.updatePaymentPolicy(method)]
    case .manualElectronicPaymentDisabled:
        [.configureElectronicPayment]
    case .cashierAdjustmentsUnsupported:
        [.manualReview(String(localized: "Questa cassa non applica sconti ne' registra mance: correggi dal gestionale.", bundle: .module))]
    case .invalidDiscount(_, let maximum):
        [.reduceDiscount(maximum: maximum)]
    case .discountBelowAmountPaid:
        [.manualReview(String(localized: "Annulla prima un pagamento, poi riapplica lo sconto.", bundle: .module))]
    case .invalidTip:
        [.manualReview(String(localized: "Inserisci una mancia positiva.", bundle: .module))]
    case .paymentReversalUnsupported:
        [.manualReview(String(localized: "Abilita uno store che supporti l'annullo dei pagamenti o correggi dal gestionale.", bundle: .module))]
    case .paymentAlreadyFiscalized:
        [.manualReview(String(localized: "Dopo lo scontrino serve un flusso di reso o rettifica fiscale.", bundle: .module))]
    case .noPaymentToVoid:
        [.manualReview(String(localized: "Registra un pagamento prima di chiedere l'annullo.", bundle: .module))]
    case .fiscalEmissionAlreadyInProgress:
        [.manualReview(String(localized: "Attendi la conclusione dell'emissione fiscale in corso.", bundle: .module))]
    case .electronicPaymentRecordingFailed(_, let reason):
        [.inspectRepository(reason), .manualReview(String(localized: "Riconcilia il pagamento POS approvato prima di continuare.", bundle: .module))]
    }
}

/// Converte i blocchi rilevati in suggerimenti di recupero.
///
/// Da quando capability e prontezza condividono un vocabolario solo, questo
/// `switch` copre **ogni** blocco: prima ne vedeva otto su diciannove, e i motivi
/// di capability — metodo disabilitato, POS manuale spento, punti insufficienti —
/// non avevano un suggerimento perche' vivevano in un'altra enumerazione.
public func checkoutRepairSuggestions(
    for issues: [CheckoutBlocker]
) -> [CheckoutRepairSuggestion] {
    issues.flatMap { issue -> [CheckoutRepairSuggestion] in
        switch issue {
        case .noOutstandingAmount:
            [.manualReview(String(localized: "Non resta nulla da incassare: procedi al saldo.", bundle: .module))]
        case .paymentMethodDisabled(let method):
            [.updatePaymentPolicy(method)]
        case .manualElectronicPaymentDisabled:
            [.configureElectronicPayment]
        case .alreadySuspended:
            [.manualReview(String(localized: "Il conto e' gia' sospeso: da qui si salda, non si sospende di nuovo.", bundle: .module))]
        case .noRedeemablePoints:
            [.manualReview(String(localized: "Il cliente non ha punti riscattabili su questo conto.", bundle: .module))]
        case .invalidBill(let errors):
            [.fixBillData(errors)]
        case .emptyBill:
            [.manualReview(String(localized: "Aggiungi almeno una riga vendibile al conto.", bundle: .module))]
        case .notFullyPaid(let amount):
            [.collectOutstanding(amount)]
        case .missingCustomer:
            [.attachCustomer]
        case .suspendedBillsNotSupported:
            [.manualReview(String(localized: "Questo scenario non supporta conti sospesi: chiudi la vendita subito.", bundle: .module))]
        case .nothingToSuspend:
            [.manualReview(String(localized: "Non c'e residuo da sospendere.", bundle: .module))]
        case .alreadyFiscalized(let kind):
            [.manualReview(String(localized: "Il documento \(kind.rawValue) e' gia' stato emesso: per rettificare serve un reso.", bundle: .module))]
        case .needsReconciliation(let emission):
            [.reconcileFiscalEmission(emission, actions: checkoutRecoveryActions(for: emission))]
        }
    }
}

/// Genera suggerimenti di recupero dallo stato del conto.
func checkoutRepairSuggestions(
    for snapshot: CheckoutState
) -> [CheckoutRepairSuggestion] {
    if !snapshot.recoveryActions.isEmpty,
       let reason = snapshot.capabilities.disabledReasons.first(where: { capabilityReason in
           if case .needsReconciliation = capabilityReason { return true }
           return false
       }),
       case .needsReconciliation(let emission) = reason {
        return [.reconcileFiscalEmission(emission, actions: snapshot.recoveryActions)]
    }

    if !snapshot.settlementReadiness.isReady {
        return checkoutRepairSuggestions(for: snapshot.settlementReadiness.issues)
    }

    if !snapshot.suspensionReadiness.isReady && snapshot.recommendedAction == .attachCustomerForSuspension {
        return checkoutRepairSuggestions(for: snapshot.suspensionReadiness.issues)
    }

    let paymentMethods = snapshot.capabilities.disabledReasons.compactMap { reason -> PaymentMethodDB? in
        if case .paymentMethodDisabled(let method) = reason { return method }
        return nil
    }
    if !paymentMethods.isEmpty {
        return paymentMethods.map { .updatePaymentPolicy($0) }
    }

    return []
}

/// Typed result of attempting one checkout repair.
///
/// Protected actions never execute automatically. In particular, this includes
/// payment, fiscal, loyalty-value, discount, and tip mutations.
public enum CheckoutRepairOutcome: Sendable, Equatable {
    case succeeded(suggestion: CheckoutRepairSuggestion, attempts: Int)
    case exhausted(
        suggestion: CheckoutRepairSuggestion,
        attempts: Int,
        failure: CheckoutFailure?
    )
    case protected(suggestion: CheckoutRepairSuggestion)
    case cancelled(suggestion: CheckoutRepairSuggestion, attempts: Int)
}
