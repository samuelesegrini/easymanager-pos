public import Foundation
public import EMCore
import EMHardwareKit
public import EMFiscalIT
public import EMMoney
internal import EMDesignSystem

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
    /// Il contesto operativo non supporta i conti sospesi.
    case suspendedBillsNotSupported(CheckoutScenario)
    /// Il conto non contiene righe vendibili.
    case emptyBill
    /// Il conto non è ancora completamente pagato.
    case notFullyPaid(Money)
    /// Non ci sono punti loyalty riscattabili.
    case noRedeemablePoints
    /// L'ordine ha già ricevuto questo documento fiscale.
    case alreadyFiscalized(FiscalDocumentKind)
    /// Esiste un documento emesso dalla RT che richiede riconciliazione locale.
    case needsReconciliation(FiscalEmissionResult)

    /// Messaggio breve adatto a tooltip, note di disabilitazione o diagnostica.
    public var displayMessage: String {
        switch self {
        case .noOutstandingAmount:
            String(localized: "Non resta nulla da incassare.", bundle: .module)
        case .paymentMethodDisabled(let method):
            String(localized: "Metodo \(method.rawValue) disabilitato su questa cassa.", bundle: .module)
        case .manualElectronicPaymentDisabled:
            String(localized: "POS manuale disabilitato su questa cassa.", bundle: .module)
        case .missingCustomer:
            String(localized: "Serve un cliente agganciato.", bundle: .module)
        case .alreadySuspended:
            String(localized: "Il conto è già sospeso.", bundle: .module)
        case .suspendedBillsNotSupported(let scenario):
            String(localized: "I sospesi non sono abilitati per \(scenario.displayName).", bundle: .module)
        case .emptyBill:
            String(localized: "Il conto non contiene righe.", bundle: .module)
        case .notFullyPaid(let amount):
            String(localized: "Mancano ancora \(EMMoneyFormat.testo(cents: amount.cents)).", bundle: .module)
        case .noRedeemablePoints:
            String(localized: "Nessun punto riscattabile.", bundle: .module)
        case .alreadyFiscalized(let kind):
            String(localized: "Il conto ha già il documento \(kind.rawValue).", bundle: .module)
        case .needsReconciliation(let emission):
            String(localized: "Documento \(emission.documentNumber) da riconciliare.", bundle: .module)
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
    /// Il contesto operativo non supporta i sospesi.
    case suspendedBillsNotSupported(CheckoutScenario)
    /// Non c'è nulla da sospendere.
    case nothingToSuspend
    /// L'ordine ha già ricevuto il documento fiscale che chiuderebbe l'incasso.
    case alreadyFiscalized(FiscalDocumentKind)
    /// Un documento emesso richiede riconciliazione prima di proseguire.
    case pendingFiscalReconciliation(FiscalEmissionResult)

    /// Messaggio operativo adatto a UI e log.
    public var displayMessage: String {
        switch self {
        case .invalidBill:
            String(localized: "Il conto contiene dati non validi.", bundle: .module)
        case .emptyBill:
            String(localized: "Il conto non contiene righe.", bundle: .module)
        case .notFullyPaid(let amount):
            String(localized: "Mancano ancora \(EMMoneyFormat.testo(cents: amount.cents)).", bundle: .module)
        case .missingCustomerForSuspension:
            String(localized: "Aggancia un cliente prima di lasciare il conto in sospeso.", bundle: .module)
        case .suspendedBillsNotSupported(let scenario):
            String(localized: "I sospesi non sono disponibili per \(scenario.displayName).", bundle: .module)
        case .nothingToSuspend:
            String(localized: "Non c'è residuo da sospendere.", bundle: .module)
        case .alreadyFiscalized(let kind):
            String(localized: "Il conto ha già il documento \(kind.rawValue): non si batte due volte.", bundle: .module)
        case .pendingFiscalReconciliation(let emission):
            String(localized: "Riconcilia il documento \(emission.documentNumber) prima di continuare.", bundle: .module)
        }
    }

}

/// Esito della checklist pre-operazione.
public struct CheckoutReadiness: Sendable, Equatable {
    /// Problemi rilevati nella sessione corrente.
    public let issues: [CheckoutReadinessIssue]

    public init(issues: [CheckoutReadinessIssue]) {
        self.issues = issues
    }

    /// `true` quando non sono presenti problemi bloccanti.
    public var isReady: Bool {
        issues.isEmpty
    }
}

/// Preview di un documento fiscale prima dell'emissione sulla RT.
public struct CheckoutFiscalPreview: Sendable {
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

    public init(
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
    public var title: String {
        switch self {
        case .retryFiscalDocumentRegistration:
            String(localized: "Riprova registrazione documento", bundle: .module)
        case .retryOrderFiscalStamp:
            String(localized: "Riprova timbro ordine", bundle: .module)
        case .openFiscalDiagnostics:
            String(localized: "Apri diagnostica fiscale", bundle: .module)
        case .blockFiscalEmissionUntilReconciled:
            String(localized: "Blocca nuove emissioni", bundle: .module)
        }
    }

}

/// Valuta se una sessione può essere saldata con documento fiscale finale.
func checkoutReadinessForSettlement(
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
    if session.isSettlementFiscalized {
        issues.append(.alreadyFiscalized(session.settlementFiscalKind))
    }
    return CheckoutReadiness(issues: issues)
}

/// Valuta se una sessione può essere lasciata in sospeso.
func checkoutReadinessForSuspension(
    session: CheckoutSession,
    scenario: CheckoutScenario = .restaurant,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutReadiness {
    var issues = checkoutBaseReadinessIssues(
        session: session,
        lastFiscalEmission: lastFiscalEmission
    )
    if session.customer == nil {
        issues.append(.missingCustomerForSuspension)
    }
    if !scenario.supportsSuspendedBills {
        issues.append(.suspendedBillsNotSupported(scenario))
    }
    if session.isSaleFiscalized {
        issues.append(.alreadyFiscalized(.scontrino))
    }
    if session.outstanding <= .zero {
        issues.append(.nothingToSuspend)
    }
    return CheckoutReadiness(issues: issues)
}

/// Costruisce la preview del documento che verrebbe emesso al saldo.
func previewSettlementFiscalReceipt(
    session: CheckoutSession,
    originalDocument: FiscalDocument? = nil,
    fiscalProfile: FiscalProfile = .italianRestaurant
) throws(CheckoutFailure) -> CheckoutFiscalPreview {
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
func previewSuspensionFiscalReceipt(
    session: CheckoutSession,
    fiscalProfile: FiscalProfile = .italianRestaurant
) throws(CheckoutFailure) -> CheckoutFiscalPreview {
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
func checkoutRecoveryActions(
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

private func checkoutBaseReadinessIssues(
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
