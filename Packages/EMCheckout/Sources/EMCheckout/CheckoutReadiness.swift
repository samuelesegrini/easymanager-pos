public import Foundation
public import EMMoney

/// Il motivo per cui un'azione di cassa **non si può fare adesso**.
///
/// È l'atomo su cui si reggono tutte le viste dello stato: una capability è
/// «questa azione non ha blocchi», la prontezza è «il saldo, o la sospensione,
/// non ha blocchi», l'azione consigliata è «fra quelle senza blocchi, questa», e
/// una riparazione è «così si toglie questo blocco».
///
/// Prima erano due enumerazioni — `CheckoutBlocker` e
/// `CheckoutBlocker` — che condividevano sei casi su otto. Due vocabolari
/// per la stessa cosa significano una regola che cambia in due posti e un
/// compilatore che non aiuta, perché ciascuno è esaustivo per conto proprio.
///
/// Un blocco **non** è un errore: si conosce *prima* di provare e serve a
/// spegnere un pulsante. Un errore (``CheckoutFailure``) si scopre *dopo* aver
/// provato e serve a spiegare cosa è andato storto. Lo stesso fatto — «manca il
/// cliente» — è l'uno o l'altro a seconda di quando lo si guarda.
public enum CheckoutBlocker: Sendable, Equatable {
    /// Non c'è un importo residuo da incassare.
    case noOutstandingAmount
    /// Il metodo di pagamento è disabilitato dalla policy della cassa.
    case paymentMethodDisabled(CheckoutPaymentMethod)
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
    /// Il conto non supera la validazione strutturale.
    case invalidBill([BillValidationError])
    /// Il conto non è ancora completamente pagato.
    case notFullyPaid(Money)
    /// Non c'è residuo da lasciare in sospeso.
    case nothingToSuspend
    /// Non ci sono punti loyalty riscattabili.
    case noRedeemablePoints
    /// L'ordine ha già ricevuto questo documento fiscale.
    case alreadyFiscalized(FiscalDocumentKind)
    /// Esiste un documento emesso dalla RT che richiede riconciliazione locale.
    case needsReconciliation(FiscalEmissionResult)
    /// Un pagamento con carta ha un esito incerto: va verificato prima di altro.
    case terminalPaymentPending(CheckoutTerminalAttempt)
    /// Questa postazione non ha un registratore telematico.
    case fiscalDeviceMissing
    /// Il codice lotteria vale solo su un conto da almeno un euro pagato per
    /// intero con strumenti elettronici.
    case lotteryNeedsElectronicPayment
}

/// Esito della checklist pre-operazione.
public struct CheckoutReadiness: Sendable, Equatable {
    /// Problemi rilevati nella sessione corrente.
    public let issues: [CheckoutBlocker]

    public init(issues: [CheckoutBlocker]) {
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
    public let receipt: CheckoutFiscalReceipt
    /// Totale del documento.
    public let total: Money
    /// Importo non riscosso, se il documento lascia il conto in sospeso.
    public let unpaid: Money
    /// Documento originale richiamato, se la preview riguarda un saldo sospeso.
    public let parentDocumentId: UUID?

    public init(
        kind: FiscalDocumentKind,
        receipt: CheckoutFiscalReceipt,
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

}

/// Valuta se una sessione può essere saldata con documento fiscale finale.
///
/// È la stessa tabella che accende o spegne il pulsante: se qui e là le
/// risposte divergessero, il cassiere vedrebbe «Salda» acceso e riceverebbe un
/// rifiuto.
func checkoutReadinessForSettlement(
    session: CheckoutSession,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutReadiness {
    CheckoutReadiness(issues: checkoutBlockers(
        for: .settle,
        in: CheckoutBlockerContext(session: session, lastFiscalEmission: lastFiscalEmission)
    ))
}

/// Valuta se una sessione può essere lasciata in sospeso.
func checkoutReadinessForSuspension(
    session: CheckoutSession,
    scenario: CheckoutScenario = .restaurant,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutReadiness {
    CheckoutReadiness(issues: checkoutBlockers(
        for: .suspend,
        in: CheckoutBlockerContext(
            session: session,
            scenario: scenario,
            lastFiscalEmission: lastFiscalEmission
        )
    ))
}

/// Costruisce la preview del documento che verrebbe emesso al saldo.
func previewSettlementFiscalReceipt(
    session: CheckoutSession,
    originalDocument: FiscalDocument? = nil,
    customer: CheckoutReceiptCustomer? = nil,
    fiscalProfile: FiscalProfile = .italianRestaurant
) throws(CheckoutFailure) -> CheckoutFiscalPreview {
    let reference = originalDocument.map {
        CheckoutFiscalReceipt.Reference(documentNumber: $0.docNumber ?? "", date: $0.docDate)
    }
    let receipt = try buildBalancedFiscalReceipt(
        bill: session.bill,
        payments: session.payments,
        reference: reference,
        customer: customer,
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
