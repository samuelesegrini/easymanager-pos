public import EMCore
public import EMHardwareKit

/// Motivo per cui una capability non è disponibile nella sessione corrente.
public enum CheckoutCapabilityReason: Sendable, Equatable {
    /// Non c'è un importo residuo da incassare.
    case noOutstandingAmount
    /// Il metodo di pagamento è disabilitato dalla policy della cassa.
    case paymentMethodDisabled(PaymentMethodDB)
    /// Il POS manuale è disabilitato dalla policy della cassa.
    case manualElectronicPaymentDisabled
    /// Serve un cliente agganciato per completare l'azione.
    case missingCustomer
    /// Il conto è già sospeso.
    case alreadySuspended
    /// Il conto non contiene righe vendibili.
    case emptyBill
    /// Il conto non è ancora completamente pagato.
    case notFullyPaid(Money)
    /// Non ci sono punti loyalty riscattabili.
    case noRedeemablePoints
    /// Esiste un documento emesso dalla RT che richiede riconciliazione locale.
    case needsReconciliation(FiscalEmissionResult)

    /// Messaggio breve adatto a tooltip, note di disabilitazione o diagnostica.
    nonisolated public var displayMessage: String {
        switch self {
        case .noOutstandingAmount:
            "Non resta nulla da incassare."
        case .paymentMethodDisabled(let method):
            "Metodo \(method.rawValue) disabilitato su questa cassa."
        case .manualElectronicPaymentDisabled:
            "POS manuale disabilitato su questa cassa."
        case .missingCustomer:
            "Serve un cliente agganciato."
        case .alreadySuspended:
            "Il conto è già sospeso."
        case .emptyBill:
            "Il conto non contiene righe."
        case .notFullyPaid(let amount):
            "Mancano ancora \(amount.formatted()) €."
        case .noRedeemablePoints:
            "Nessun punto riscattabile."
        case .needsReconciliation(let emission):
            "Documento \(emission.documentNumber) da riconciliare."
        }
    }
}

/// Problema che impedisce una chiusura fiscale immediata.
public enum CheckoutReadinessIssue: Sendable, Equatable {
    /// Il conto non supera la validazione di dominio.
    case invalidBill([BillValidationError])
    /// Il conto non contiene righe vendibili.
    case emptyBill
    /// Il residuo non è ancora coperto.
    case notFullyPaid(Money)
    /// La sospensione richiede un cliente agganciato.
    case missingCustomerForSuspension
    /// Non c'è nulla da sospendere.
    case nothingToSuspend
    /// Un documento emesso richiede riconciliazione prima di proseguire.
    case pendingFiscalReconciliation(FiscalEmissionResult)

    /// Messaggio operativo adatto a UI e log.
    nonisolated public var displayMessage: String {
        switch self {
        case .invalidBill:
            "Il conto contiene dati non validi."
        case .emptyBill:
            "Il conto non contiene righe."
        case .notFullyPaid(let amount):
            "Mancano ancora \(amount.formatted()) €."
        case .missingCustomerForSuspension:
            "Aggancia un cliente prima di lasciare il conto in sospeso."
        case .nothingToSuspend:
            "Non c'è residuo da sospendere."
        case .pendingFiscalReconciliation(let emission):
            "Riconcilia il documento \(emission.documentNumber) prima di continuare."
        }
    }
}

/// Esito della checklist pre-operazione.
public struct CheckoutReadiness: Sendable, Equatable {
    /// Problemi rilevati nella sessione corrente.
    public let issues: [CheckoutReadinessIssue]

    nonisolated public init(issues: [CheckoutReadinessIssue]) {
        self.issues = issues
    }

    /// `true` quando non sono presenti problemi bloccanti.
    nonisolated public var isReady: Bool {
        issues.isEmpty
    }
}

/// Preview di un documento fiscale prima dell'emissione sulla RT.
public struct CheckoutFiscalPreview: Sendable, Equatable {
    /// Tipo di documento che verrebbe emesso.
    public let kind: FiscalDocumentKind
    /// Documento commerciale costruito con le stesse regole dell'emissione reale.
    public let receipt: FiscalReceipt
    /// Totale del documento.
    public let total: Money
    /// Importo non riscosso, se il documento lascia il conto in sospeso.
    public let unpaid: Money
    /// Documento originale richiamato, se la preview riguarda un saldo sospeso.
    public let parentDocumentId: UUID?

    nonisolated public init(
        kind: FiscalDocumentKind,
        receipt: FiscalReceipt,
        total: Money,
        unpaid: Money = .zero,
        parentDocumentId: UUID? = nil
    ) {
        self.kind = kind
        self.receipt = receipt
        self.total = total
        self.unpaid = unpaid
        self.parentDocumentId = parentDocumentId
    }
}

/// Azione di recupero suggerita dal dominio.
public enum CheckoutRecoveryAction: Sendable, Equatable {
    /// Registra di nuovo nel registro locale un documento già emesso dalla RT.
    case retryFiscalDocumentRegistration(FiscalEmissionResult)
    /// Timbra di nuovo l'ordine con il numero documento già emesso dalla RT.
    case retryOrderFiscalStamp(FiscalEmissionResult)
    /// Apri una diagnostica fiscale dettagliata per la sessione.
    case openFiscalDiagnostics(FiscalEmissionResult)
    /// Blocca nuove emissioni finché il documento non viene riconciliato.
    case blockFiscalEmissionUntilReconciled(FiscalEmissionResult)

    /// Messaggio breve per UI operative.
    nonisolated public var title: String {
        switch self {
        case .retryFiscalDocumentRegistration:
            "Riprova registrazione documento"
        case .retryOrderFiscalStamp:
            "Riprova timbro ordine"
        case .openFiscalDiagnostics:
            "Apri diagnostica fiscale"
        case .blockFiscalEmissionUntilReconciled:
            "Blocca nuove emissioni"
        }
    }
}

/// Valuta se una sessione può essere saldata con documento fiscale finale.
nonisolated public func checkoutReadinessForSettlement(
    session: CheckoutSession,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutReadiness {
    var issues = checkoutBaseReadinessIssues(
        session: session,
        lastFiscalEmission: lastFiscalEmission
    )
    if session.outstanding > .zero {
        issues.append(.notFullyPaid(session.outstanding))
    }
    return CheckoutReadiness(issues: issues)
}

/// Valuta se una sessione può essere lasciata in sospeso.
nonisolated public func checkoutReadinessForSuspension(
    session: CheckoutSession,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutReadiness {
    var issues = checkoutBaseReadinessIssues(
        session: session,
        lastFiscalEmission: lastFiscalEmission
    )
    if session.customer == nil {
        issues.append(.missingCustomerForSuspension)
    }
    if session.outstanding <= .zero {
        issues.append(.nothingToSuspend)
    }
    return CheckoutReadiness(issues: issues)
}

/// Costruisce la preview del documento che verrebbe emesso al saldo.
nonisolated public func previewSettlementFiscalReceipt(
    session: CheckoutSession,
    originalDocument: FiscalDocument? = nil,
    fiscalProfile: FiscalProfile = .italianRestaurant
) throws -> CheckoutFiscalPreview {
    let reference = originalDocument.map {
        FiscalReceipt.Reference(documentNumber: $0.docNumber ?? "", date: $0.docDate)
    }
    let receipt = try buildBalancedFiscalReceipt(
        bill: session.bill,
        payments: session.payments,
        reference: reference,
        fiscalProfile: fiscalProfile
    )
    return CheckoutFiscalPreview(
        kind: settlementFiscalDocumentKind(isSuspended: session.isSuspended),
        receipt: receipt,
        total: session.bill.total,
        parentDocumentId: originalDocument?.id
    )
}

/// Costruisce la preview del documento che verrebbe emesso lasciando un sospeso.
nonisolated public func previewSuspensionFiscalReceipt(
    session: CheckoutSession,
    fiscalProfile: FiscalProfile = .italianRestaurant
) throws -> CheckoutFiscalPreview {
    let receipt = try buildBalancedFiscalReceipt(
        bill: session.bill,
        payments: session.payments,
        unpaid: session.outstanding,
        fiscalProfile: fiscalProfile
    )
    return CheckoutFiscalPreview(
        kind: .scontrino,
        receipt: receipt,
        total: session.bill.total,
        unpaid: session.outstanding
    )
}

/// Suggerisce le azioni di recupero disponibili per l'ultima emissione fiscale.
nonisolated public func checkoutRecoveryActions(
    for emission: FiscalEmissionResult?
) -> [CheckoutRecoveryAction] {
    guard let emission, emission.needsReconciliation else { return [] }

    var actions: [CheckoutRecoveryAction] = []
    if !emission.stampedOrder {
        actions.append(.retryOrderFiscalStamp(emission))
    }
    if emission.recordedDocumentId == nil {
        actions.append(.retryFiscalDocumentRegistration(emission))
    }
    actions.append(.openFiscalDiagnostics(emission))
    actions.append(.blockFiscalEmissionUntilReconciled(emission))
    return actions
}

nonisolated private func checkoutBaseReadinessIssues(
    session: CheckoutSession,
    lastFiscalEmission: FiscalEmissionResult?
) -> [CheckoutReadinessIssue] {
    var issues: [CheckoutReadinessIssue] = []
    let validationErrors = session.bill.validationErrors
    if !validationErrors.isEmpty {
        issues.append(.invalidBill(validationErrors))
    }
    if session.bill.lines.isEmpty {
        issues.append(.emptyBill)
    }
    if let lastFiscalEmission, lastFiscalEmission.needsReconciliation {
        issues.append(.pendingFiscalReconciliation(lastFiscalEmission))
    }
    return issues
}
