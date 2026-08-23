public import EMCore
import EMHardwareKit
import EMFiscalIT
public import EMMoney

/// Le azioni disponibili nella sessione di checkout corrente.
///
/// Usa questo valore per abilitare, disabilitare o instradare azioni di UI senza
/// duplicare le regole di checkout nell'app host. Il modello lo ricalcola dalla
/// sessione corrente e dallo stato loyalty.
public struct CheckoutCapabilities: Sendable, Equatable {
    /// Indica se il cassiere può agganciare, staccare o sostituire un cliente.
    public let canAttachCustomer: Bool
    /// Indica se il cassiere può registrare un altro pagamento.
    public let canRecordPayment: Bool
    /// Indica se il cassiere può registrare contanti.
    public let canTakeCash: Bool
    /// Indica se il cassiere può registrare un pagamento elettronico.
    public let canTakeElectronic: Bool
    /// Indica se il cassiere può registrare buoni pasto.
    public let canTakeVoucher: Bool
    /// Indica se il cassiere può registrare manualmente un pagamento POS.
    public let canEnterManualElectronicReference: Bool
    /// Indica se i punti loyalty possono essere riscattati in questo momento.
    public let canRedeemPoints: Bool
    /// Indica se il conto può essere saldato con un documento fiscale finale.
    public let canSettle: Bool
    /// Indica se il conto può essere sospeso sul cliente agganciato.
    public let canSuspend: Bool
    /// Indica se la prossima azione ad alto impatto può emettere un documento fiscale.
    public let canEmitFiscalDocument: Bool
    /// Indica se la sospensione è bloccata solo perché non c'è un cliente agganciato.
    public let requiresCustomerForSuspension: Bool
    /// Motivi di disabilitazione rilevati per le azioni non disponibili.
    public let disabledReasons: [CheckoutBlocker]
    /// Importo non ancora incassato.
    public let outstanding: Money
    /// Numero massimo corrente di punti loyalty riscattabili.
    public let redeemablePoints: Int

    public init(
        canAttachCustomer: Bool,
        canRecordPayment: Bool,
        canTakeCash: Bool,
        canTakeElectronic: Bool,
        canTakeVoucher: Bool,
        canEnterManualElectronicReference: Bool,
        canRedeemPoints: Bool,
        canSettle: Bool,
        canSuspend: Bool,
        canEmitFiscalDocument: Bool,
        requiresCustomerForSuspension: Bool,
        disabledReasons: [CheckoutBlocker] = [],
        outstanding: Money,
        redeemablePoints: Int
    ) {
        self.canAttachCustomer = canAttachCustomer
        self.canRecordPayment = canRecordPayment
        self.canTakeCash = canTakeCash
        self.canTakeElectronic = canTakeElectronic
        self.canTakeVoucher = canTakeVoucher
        self.canEnterManualElectronicReference = canEnterManualElectronicReference
        self.canRedeemPoints = canRedeemPoints
        self.canSettle = canSettle
        self.canSuspend = canSuspend
        self.canEmitFiscalDocument = canEmitFiscalDocument
        self.requiresCustomerForSuspension = requiresCustomerForSuspension
        self.disabledReasons = disabledReasons
        self.outstanding = outstanding
        self.redeemablePoints = redeemablePoints
    }

    /// Metodi di pagamento attualmente registrabili, nell'ordine proposto dalla cassa.
    public var availablePaymentMethods: [PaymentMethodDB] {
        var methods: [PaymentMethodDB] = []
        if canTakeCash {
            methods.append(.contanti)
        }
        if canTakeElectronic {
            methods.append(.pos)
        }
        if canTakeVoucher {
            methods.append(.buonoPasto)
        }
        return methods
    }
}

/// Deriva le capability di checkout da uno snapshot immutabile della sessione.
///
/// Usa questo helper in flow custom, preview e test che non possiedono
/// un'istanza viva di ``CheckoutModel``.
func checkoutCapabilities(
    for session: CheckoutSession,
    redeemablePoints: Int,
    scenario: CheckoutScenario = .restaurant,
    paymentPolicy: CheckoutPaymentPolicy = .standard,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutCapabilities {
    let hasOutstanding = session.outstanding > .zero
    let hasCustomer = session.customer != nil
    let requiresReconciliation = lastFiscalEmission?.needsReconciliation == true
    // Un conto che non supera la validazione strutturale non emette documenti.
    // La prontezza lo diceva già; qui non veniva guardato, e il cassiere si
    // trovava «Salda» acceso su un conto che `settle()` avrebbe poi rifiutato.
    let validationErrors = session.bill.validationErrors
    let isStructurallyValid = validationErrors.isEmpty
    let canTakeCash = hasOutstanding && !requiresReconciliation && paymentPolicy.enables(.contanti)
    let canTakeElectronic = hasOutstanding && !requiresReconciliation && paymentPolicy.enables(.pos)
    let canTakeVoucher = hasOutstanding && !requiresReconciliation && paymentPolicy.enables(.buonoPasto)
    let canSuspend = hasOutstanding && hasCustomer && !requiresReconciliation
        && scenario.supportsSuspendedBills && !session.isSaleFiscalized
        && isStructurallyValid
    // Un conto già chiuso da un documento fiscale non si ribatte: la RT
    // emetterebbe un secondo documento e l'incasso risulterebbe due volte.
    let canSettle = !hasOutstanding && !session.bill.lines.isEmpty
        && !requiresReconciliation && !session.isSettlementFiscalized
        && isStructurallyValid
    var disabledReasons: [CheckoutBlocker] = []

    if !hasOutstanding {
        disabledReasons.append(.noOutstandingAmount)
    }
    if session.isSettlementFiscalized {
        disabledReasons.append(.alreadyFiscalized(session.settlementFiscalKind))
    }
    if hasOutstanding && !paymentPolicy.enables(.contanti) {
        disabledReasons.append(.paymentMethodDisabled(.contanti))
    }
    if hasOutstanding && !paymentPolicy.enables(.pos) {
        disabledReasons.append(.paymentMethodDisabled(.pos))
    }
    if hasOutstanding && paymentPolicy.enables(.pos) && !paymentPolicy.allowsManualElectronicReference {
        disabledReasons.append(.manualElectronicPaymentDisabled)
    }
    if hasOutstanding && !paymentPolicy.enables(.buonoPasto) {
        disabledReasons.append(.paymentMethodDisabled(.buonoPasto))
    }
    if hasOutstanding && !hasCustomer {
        disabledReasons.append(.missingCustomer)
    }
    if session.isSuspended {
        disabledReasons.append(.alreadySuspended)
    }
    if hasOutstanding && !scenario.supportsSuspendedBills {
        disabledReasons.append(.suspendedBillsNotSupported(scenario))
    }
    if session.bill.lines.isEmpty {
        disabledReasons.append(.emptyBill)
    }
    if !isStructurallyValid {
        disabledReasons.append(.invalidBill(validationErrors))
    }
    if hasOutstanding {
        disabledReasons.append(.notFullyPaid(session.outstanding))
    }
    if !(hasOutstanding && hasCustomer && redeemablePoints > 0 && paymentPolicy.enables(.altro)) {
        disabledReasons.append(.noRedeemablePoints)
    }
    if let lastFiscalEmission, lastFiscalEmission.needsReconciliation {
        disabledReasons.append(.needsReconciliation(lastFiscalEmission))
    }

    return CheckoutCapabilities(
        canAttachCustomer: !requiresReconciliation,
        canRecordPayment: canTakeCash || canTakeElectronic || canTakeVoucher,
        canTakeCash: canTakeCash,
        canTakeElectronic: canTakeElectronic,
        canTakeVoucher: canTakeVoucher,
        canEnterManualElectronicReference: canTakeElectronic && paymentPolicy.allowsManualElectronicReference,
        canRedeemPoints: hasOutstanding && hasCustomer && redeemablePoints > 0 && !requiresReconciliation && paymentPolicy.enables(.altro),
        canSettle: canSettle,
        canSuspend: canSuspend,
        canEmitFiscalDocument: canSettle || canSuspend,
        requiresCustomerForSuspension: hasOutstanding && !hasCustomer && !requiresReconciliation,
        disabledReasons: disabledReasons,
        outstanding: session.outstanding,
        redeemablePoints: redeemablePoints
    )
}
