public import EMMoney

/// Motivo tipizzato per cui il checkout richiede una decisione dell'operatore.
public enum CheckoutManualReviewReason: Sendable, Equatable, Identifiable {
    case emptyBill
    case alreadySuspended
    case noOutstandingAmount
    case nothingToSuspend
    case suspendedBillsNotSupported
    case alreadyFiscalized(FiscalDocumentKind)
    case missingOriginalFiscalDocument
    case operationAlreadyInProgress
    case mutationOutcomeUncertain
    case invalidSplitWays
    case invalidPaymentAmount(CheckoutPaymentMethod)
    case cashierAdjustmentsUnsupported
    case discountBelowAmountPaid
    case invalidTip
    case paymentReversalUnsupported
    case paymentAlreadyFiscalized
    case noPaymentToVoid
    case fiscalEmissionAlreadyInProgress
    case electronicPaymentRecordingFailed
    case noRedeemablePoints
    case paymentDeclined
    case paymentTerminalBusy
    case fiscalDeviceMissing
    case fiscalOutcomeUnknown
    case lotteryNeedsElectronicPayment

    public var id: String {
        switch self {
        case .emptyBill: "emptyBill"
        case .alreadySuspended: "alreadySuspended"
        case .noOutstandingAmount: "noOutstandingAmount"
        case .nothingToSuspend: "nothingToSuspend"
        case .suspendedBillsNotSupported: "suspendedBillsNotSupported"
        case .alreadyFiscalized(let kind): "alreadyFiscalized-\(kind.rawValue)"
        case .missingOriginalFiscalDocument: "missingOriginalFiscalDocument"
        case .operationAlreadyInProgress: "operationAlreadyInProgress"
        case .mutationOutcomeUncertain: "mutationOutcomeUncertain"
        case .invalidSplitWays: "invalidSplitWays"
        case .invalidPaymentAmount(let method): "invalidPaymentAmount-\(method.rawValue)"
        case .cashierAdjustmentsUnsupported: "cashierAdjustmentsUnsupported"
        case .discountBelowAmountPaid: "discountBelowAmountPaid"
        case .invalidTip: "invalidTip"
        case .paymentReversalUnsupported: "paymentReversalUnsupported"
        case .paymentAlreadyFiscalized: "paymentAlreadyFiscalized"
        case .noPaymentToVoid: "noPaymentToVoid"
        case .fiscalEmissionAlreadyInProgress: "fiscalEmissionAlreadyInProgress"
        case .electronicPaymentRecordingFailed: "electronicPaymentRecordingFailed"
        case .noRedeemablePoints: "noRedeemablePoints"
        case .paymentDeclined: "paymentDeclined"
        case .paymentTerminalBusy: "paymentTerminalBusy"
        case .fiscalDeviceMissing: "fiscalDeviceMissing"
        case .fiscalOutcomeUnknown: "fiscalOutcomeUnknown"
        case .lotteryNeedsElectronicPayment: "lotteryNeedsElectronicPayment"
        }
    }
}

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
    case reduceTenderedAmount(method: CheckoutPaymentMethod, maximum: Money)

    /// Riduci lo sconto entro il tetto della postazione.
    case reduceDiscount(maximum: Money)

    /// Usa uno dei metodi di pagamento ancora abilitati.
    case useAvailablePaymentMethods([CheckoutPaymentMethod])

    /// Abilita o configura un metodo nella policy della cassa.
    case updatePaymentPolicy(CheckoutPaymentMethod)

    /// Abilita il POS manuale o collega un terminale.
    case configureElectronicPayment

    /// Verifica un pagamento con carta prima di incassare altro.
    case verifyTerminalPayment(CheckoutTerminalAttempt)

    /// Riconcilia un documento gia emesso dalla RT prima di proseguire.
    case reconcileFiscalEmission(FiscalEmissionResult, actions: [CheckoutRecoveryAction])

    /// Controlla dispositivo fiscale, POS o rete locale.
    case inspectHardware(String)

    /// Controlla persistenza, rete o backend.
    case inspectRepository(String)

    /// Correggi dati strutturali del conto prima di fiscalizzare.
    case fixBillData([BillValidationError])

    /// Nessun recupero automatico e consigliabile.
    case manualReview(CheckoutManualReviewReason)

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
        case .verifyTerminalPayment(let attempt):
            "verifyTerminalPayment-\(attempt.id.uuidString)"
        case .reconcileFiscalEmission(let emission, let actions):
            "reconcileFiscalEmission-\(emission.documentNumber)-\(actions.count)"
        case .inspectHardware(let message):
            "inspectHardware-\(message)"
        case .inspectRepository(let message):
            "inspectRepository-\(message)"
        case .fixBillData(let errors):
            "fixBillData-\(errors.count)"
        case .manualReview(let reason):
            "manualReview-\(reason.id)"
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
             .verifyTerminalPayment,
             .reconcileFiscalEmission,
             .inspectHardware,
             .inspectRepository,
             .fixBillData,
             .manualReview:
            false
        }
    }

}

/// Converte un failure tipizzato in suggerimenti di recupero.
public func checkoutRepairSuggestions(
    for failure: CheckoutFailure,
    availableMethods: [CheckoutPaymentMethod] = []
) -> [CheckoutRepairSuggestion] {
    switch failure {
    case .checkout(.notFullyPaid(let missing)):
        [.collectOutstanding(missing)]
    case .checkout(.noCustomer):
        [.attachCustomer]
    case .checkout(.emptyBill):
        [.manualReview(.emptyBill)]
    case .checkout(.alreadySuspended):
        [.manualReview(.alreadySuspended)]
    case .checkout(.noOutstandingAmount):
        [.manualReview(.noOutstandingAmount)]
    case .checkout(.nothingToSuspend):
        [.manualReview(.nothingToSuspend)]
    case .checkout(.suspendedBillsNotSupported):
        availableMethods.isEmpty
            ? [.manualReview(.suspendedBillsNotSupported)]
            : [.useAvailablePaymentMethods(availableMethods)]
    case .checkout(.needsReconciliation(let emission)):
        [.reconcileFiscalEmission(emission, actions: checkoutRecoveryActions(for: emission))]
    case .checkout(.alreadyFiscalized(let kind)):
        [.manualReview(.alreadyFiscalized(kind))]
    case .checkout(.missingOriginalFiscalDocument):
        [.reloadSession, .manualReview(.missingOriginalFiscalDocument)]
    case .operationAlreadyInProgress:
        [.manualReview(.operationAlreadyInProgress)]
    case .fiscal:
        [.fixBillData([])]
    case .repository(let message):
        [.reloadSession, .inspectRepository(message)]
    case .mutationOutcomeUncertain(let detail):
        [.inspectRepository(detail ?? "uncertain-mutation"),
         .manualReview(.mutationOutcomeUncertain)]
    case .loyalty(let message):
        [.reloadSession, .inspectRepository(message)]
    case .hardware(let message):
        [.inspectHardware(message)]
    case .validation(.invalidBill(let errors)):
        [.fixBillData(errors)]
    case .validation(.invalidSplitWays):
        [.manualReview(.invalidSplitWays)]
    case .overpayment(let method, _, let outstanding):
        [.reduceTenderedAmount(method: method, maximum: outstanding)]
    case .invalidPaymentAmount(let method, _):
        [.manualReview(.invalidPaymentAmount(method))]
    case .paymentMethodDisabled(let method):
        [.updatePaymentPolicy(method)]
    case .manualElectronicPaymentDisabled:
        [.configureElectronicPayment]
    case .cashierAdjustmentsUnsupported:
        [.manualReview(.cashierAdjustmentsUnsupported)]
    case .invalidDiscount(_, let maximum):
        [.reduceDiscount(maximum: maximum)]
    case .discountBelowAmountPaid:
        [.manualReview(.discountBelowAmountPaid)]
    case .invalidTip:
        [.manualReview(.invalidTip)]
    case .paymentReversalUnsupported:
        [.manualReview(.paymentReversalUnsupported)]
    case .paymentAlreadyFiscalized:
        [.manualReview(.paymentAlreadyFiscalized)]
    case .noPaymentToVoid:
        [.manualReview(.noPaymentToVoid)]
    case .fiscalEmissionAlreadyInProgress:
        [.manualReview(.fiscalEmissionAlreadyInProgress)]
    case .electronicPaymentRecordingFailed(_, let reason):
        [.inspectRepository(reason), .manualReview(.electronicPaymentRecordingFailed)]
    case .closingWithoutReceiptDisabled:
        [.manualReview(.fiscalOutcomeUnknown)]
    case .paymentDeclined, .paymentCancelled:
        [.manualReview(.paymentDeclined)]
    case .paymentNotSent(let detail):
        [.inspectHardware(detail)]
    case .terminalPaymentPending(let attempt):
        [.verifyTerminalPayment(attempt)]
    case .paymentTerminalBusy:
        [.manualReview(.paymentTerminalBusy)]
    case .fiscalDeviceMissing:
        [.manualReview(.fiscalDeviceMissing)]
    case .fiscalOutcomeUnknown:
        [.manualReview(.fiscalOutcomeUnknown)]
    case .lotteryNeedsElectronicPayment:
        [.manualReview(.lotteryNeedsElectronicPayment)]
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
            [.manualReview(.noOutstandingAmount)]
        case .paymentMethodDisabled(let method):
            [.updatePaymentPolicy(method)]
        case .manualElectronicPaymentDisabled:
            [.configureElectronicPayment]
        case .alreadySuspended:
            [.manualReview(.alreadySuspended)]
        case .noRedeemablePoints:
            [.manualReview(.noRedeemablePoints)]
        case .invalidBill(let errors):
            [.fixBillData(errors)]
        case .emptyBill:
            [.manualReview(.emptyBill)]
        case .notFullyPaid(let amount):
            [.collectOutstanding(amount)]
        case .missingCustomer:
            [.attachCustomer]
        case .suspendedBillsNotSupported:
            [.manualReview(.suspendedBillsNotSupported)]
        case .nothingToSuspend:
            [.manualReview(.nothingToSuspend)]
        case .alreadyFiscalized(let kind):
            [.manualReview(.alreadyFiscalized(kind))]
        case .needsReconciliation(let emission):
            [.reconcileFiscalEmission(emission, actions: checkoutRecoveryActions(for: emission))]
        case .terminalPaymentPending(let attempt):
            [.verifyTerminalPayment(attempt)]
        case .fiscalDeviceMissing:
            [.manualReview(.fiscalDeviceMissing)]
        case .lotteryNeedsElectronicPayment:
            [.manualReview(.lotteryNeedsElectronicPayment)]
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

    let paymentMethods = snapshot.capabilities.disabledReasons.compactMap { reason -> CheckoutPaymentMethod? in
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
