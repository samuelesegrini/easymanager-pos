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
    public var availablePaymentMethods: [CheckoutPaymentMethod] {
        var methods: [CheckoutPaymentMethod] = []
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
public func checkoutCapabilities(
    for session: CheckoutSession,
    redeemablePoints: Int,
    scenario: CheckoutScenario = .restaurant,
    paymentPolicy: CheckoutPaymentPolicy = .standard,
    lastFiscalEmission: FiscalEmissionResult? = nil,
    hasFiscalDevice: Bool = true
) -> CheckoutCapabilities {
    let context = CheckoutBlockerContext(
        session: session,
        redeemablePoints: redeemablePoints,
        scenario: scenario,
        paymentPolicy: paymentPolicy,
        lastFiscalEmission: lastFiscalEmission,
        hasFiscalDevice: hasFiscalDevice
    )
    // Una capability è una domanda alla stessa tabella: «questa intenzione ha
    // blocchi?». Non c'è una seconda derivazione da tenere allineata.
    func allows(_ intent: CheckoutIntent) -> Bool {
        checkoutBlockers(for: intent, in: context).isEmpty
    }

    let canTakeCash = allows(.recordPayment(.contanti))
    let canTakeElectronic = allows(.recordPayment(.pos))
    let canTakeVoucher = allows(.recordPayment(.buonoPasto))
    let canSettle = allows(.settle)
    let canSuspend = allows(.suspend)

    // I motivi sono l'unione dei blocchi di ogni intenzione, senza ripetizioni:
    // è quello che una schermata mostra quando spiega perché un pulsante è
    // spento, e deve poter nominare qualunque blocco esista.
    var disabledReasons: [CheckoutBlocker] = []
    for intent in checkoutIntents {
        for blocker in checkoutBlockers(for: intent, in: context)
        where !disabledReasons.contains(blocker) {
            disabledReasons.append(blocker)
        }
    }

    return CheckoutCapabilities(
        canAttachCustomer: allows(.attachCustomer),
        canRecordPayment: canTakeCash || canTakeElectronic || canTakeVoucher,
        canTakeCash: canTakeCash,
        canTakeElectronic: canTakeElectronic,
        canTakeVoucher: canTakeVoucher,
        canEnterManualElectronicReference: allows(.enterManualElectronicReference),
        canRedeemPoints: allows(.redeemPoints),
        canSettle: canSettle,
        canSuspend: canSuspend,
        canEmitFiscalDocument: canSettle || canSuspend,
        requiresCustomerForSuspension: context.hasOutstanding && !context.hasCustomer
            && !context.requiresReconciliation,
        disabledReasons: disabledReasons,
        outstanding: session.outstanding,
        redeemablePoints: redeemablePoints
    )
}
