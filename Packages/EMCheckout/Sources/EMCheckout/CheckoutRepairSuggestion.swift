public import EMCore
public import EMHardwareKit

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
    nonisolated public var id: String {
        switch self {
        case .reloadSession:
            "reloadSession"
        case .attachCustomer:
            "attachCustomer"
        case .collectOutstanding(let amount):
            "collectOutstanding-\(amount.cents)"
        case .reduceTenderedAmount(let method, let maximum):
            "reduceTenderedAmount-\(method.rawValue)-\(maximum.cents)"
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
    nonisolated public var isSafeToAutoAttempt: Bool {
        switch self {
        case .reloadSession:
            true
        case .attachCustomer,
             .collectOutstanding,
             .reduceTenderedAmount,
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
    nonisolated public var displayMessage: String {
        switch self {
        case .reloadSession:
            "Ricarica il conto e riallinea lo stato della cassa."
        case .attachCustomer:
            "Aggancia un cliente per continuare."
        case .collectOutstanding(let amount):
            "Incassa ancora \(amount.formatted()) €."
        case .reduceTenderedAmount(let method, let maximum):
            "Riduci il pagamento \(method.rawValue) a \(maximum.formatted()) €."
        case .useAvailablePaymentMethods(let methods):
            "Usa un metodo disponibile: \(methods.map(\.rawValue).joined(separator: ", "))."
        case .updatePaymentPolicy(let method):
            "Abilita o configura il metodo \(method.rawValue) su questa cassa."
        case .configureElectronicPayment:
            "Collega il POS o abilita la registrazione manuale autorizzata."
        case .reconcileFiscalEmission(let emission, _):
            "Riconcilia il documento \(emission.documentNumber) prima di continuare."
        case .inspectHardware(let message):
            "Controlla hardware: \(message)."
        case .inspectRepository(let message):
            "Controlla persistenza o rete: \(message)."
        case .fixBillData:
            "Correggi i dati del conto prima di proseguire."
        case .manualReview(let message):
            message
        }
    }

    nonisolated public static func == (
        lhs: CheckoutRepairSuggestion,
        rhs: CheckoutRepairSuggestion
    ) -> Bool {
        switch (lhs, rhs) {
        case (.reloadSession, .reloadSession),
             (.attachCustomer, .attachCustomer),
             (.configureElectronicPayment, .configureElectronicPayment):
            true
        case (.collectOutstanding(let lhsAmount), .collectOutstanding(let rhsAmount)):
            lhsAmount == rhsAmount
        case (.reduceTenderedAmount(let lhsMethod, let lhsMaximum), .reduceTenderedAmount(let rhsMethod, let rhsMaximum)):
            lhsMethod == rhsMethod && lhsMaximum == rhsMaximum
        case (.useAvailablePaymentMethods(let lhsMethods), .useAvailablePaymentMethods(let rhsMethods)):
            lhsMethods == rhsMethods
        case (.updatePaymentPolicy(let lhsMethod), .updatePaymentPolicy(let rhsMethod)):
            lhsMethod == rhsMethod
        case (.reconcileFiscalEmission(let lhsEmission, let lhsActions), .reconcileFiscalEmission(let rhsEmission, let rhsActions)):
            lhsEmission == rhsEmission && lhsActions == rhsActions
        case (.inspectHardware(let lhsMessage), .inspectHardware(let rhsMessage)):
            lhsMessage == rhsMessage
        case (.inspectRepository(let lhsMessage), .inspectRepository(let rhsMessage)):
            lhsMessage == rhsMessage
        case (.fixBillData(let lhsErrors), .fixBillData(let rhsErrors)):
            lhsErrors == rhsErrors
        case (.manualReview(let lhsMessage), .manualReview(let rhsMessage)):
            lhsMessage == rhsMessage
        default:
            false
        }
    }
}

/// Converte un failure tipizzato in suggerimenti di recupero.
nonisolated public func checkoutRepairSuggestions(
    for failure: CheckoutFailure,
    availableMethods: [PaymentMethodDB] = []
) -> [CheckoutRepairSuggestion] {
    switch failure {
    case .checkout(.notFullyPaid(let missing)):
        [.collectOutstanding(missing)]
    case .checkout(.noCustomer):
        [.attachCustomer]
    case .checkout(.nothingToSuspend):
        [.manualReview("Il conto e gia coperto: procedi al saldo fiscale.")]
    case .checkout(.suspendedBillsNotSupported):
        availableMethods.isEmpty
            ? [.manualReview("Chiudi la vendita con un pagamento immediato.")]
            : [.useAvailablePaymentMethods(availableMethods)]
    case .checkout(.pendingFiscalReconciliation(let emission)):
        [.reconcileFiscalEmission(emission, actions: checkoutRecoveryActions(for: emission))]
    case .fiscal:
        [.fixBillData([])]
    case .repository(let message):
        [.reloadSession, .inspectRepository(message)]
    case .loyalty(let message):
        [.reloadSession, .inspectRepository(message)]
    case .hardware(let message):
        [.inspectHardware(message)]
    case .validation(.invalidBill(let errors)):
        [.fixBillData(errors)]
    case .validation(.invalidSplitWays):
        [.manualReview("Scegli un numero di quote positivo.")]
    case .overpayment(let method, _, let outstanding):
        [.reduceTenderedAmount(method: method, maximum: outstanding)]
    case .invalidPaymentAmount(let method, _):
        [.manualReview("Inserisci un importo positivo per \(method.rawValue).")]
    case .paymentMethodDisabled(let method):
        [.updatePaymentPolicy(method)]
    case .manualElectronicPaymentDisabled:
        [.configureElectronicPayment]
    }
}

/// Converte issue di readiness in suggerimenti di recupero.
nonisolated public func checkoutRepairSuggestions(
    for issues: [CheckoutReadinessIssue]
) -> [CheckoutRepairSuggestion] {
    issues.flatMap { issue in
        switch issue {
        case .invalidBill(let errors):
            [.fixBillData(errors)]
        case .emptyBill:
            [.manualReview("Aggiungi almeno una riga vendibile al conto.")]
        case .notFullyPaid(let amount):
            [.collectOutstanding(amount)]
        case .missingCustomerForSuspension:
            [.attachCustomer]
        case .suspendedBillsNotSupported:
            [.manualReview("Questo scenario non supporta conti sospesi: chiudi la vendita subito.")]
        case .nothingToSuspend:
            [.manualReview("Non c'e residuo da sospendere.")]
        case .pendingFiscalReconciliation(let emission):
            [.reconcileFiscalEmission(emission, actions: checkoutRecoveryActions(for: emission))]
        }
    }
}

/// Genera suggerimenti di recupero dallo snapshot operativo aggregato.
nonisolated public func checkoutRepairSuggestions(
    for snapshot: CheckoutOperationalSnapshot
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
