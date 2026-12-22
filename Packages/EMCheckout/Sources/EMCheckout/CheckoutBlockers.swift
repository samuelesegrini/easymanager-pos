internal import EMMoney

/// Cosa la cassa sta per fare.
///
/// È la domanda a cui i blocchi rispondono. Prima non esisteva: ogni vista
/// — capability, prontezza al saldo, prontezza al sospeso, azione consigliata —
/// se la poneva per conto proprio, e le risposte non coincidevano.
public enum CheckoutIntent: Sendable, Equatable, Hashable {
    /// Agganciare un cliente al conto.
    case attachCustomer
    /// Riscattare punti fedeltà come pagamento.
    case redeemPoints
    /// Registrare un pagamento con un metodo.
    case recordPayment(CheckoutPaymentMethod)
    /// Digitare a mano il riferimento di una transazione POS.
    case enterManualElectronicReference
    /// Correggere il dovuto: sconto di conto o mancia.
    case adjust
    /// Emettere il documento fiscale finale e chiudere il conto.
    case settle
    /// Lasciare il residuo in sospeso a nome di un cliente.
    case suspend
    /// Chiudere un conto pagato senza scontrino, perché la RT non stampa.
    case closeWithoutReceipt
}

/// I fatti da cui si decide se un'intenzione è possibile.
///
/// Erano sette parametri passati a mano attraverso cinque funzioni libere: ogni
/// nuovo fatto voleva sette firme cambiate, ed è così che le derivazioni hanno
/// iniziato a divergere.
struct CheckoutBlockerContext: Sendable {
    var session: CheckoutSession
    var redeemablePoints: Int = 0
    var scenario: CheckoutScenario = .restaurant
    var paymentPolicy: CheckoutPaymentPolicy = .standard
    var lastFiscalEmission: FiscalEmissionResult?
    var hasFiscalDevice = true
    var receiptCustomer: CheckoutReceiptCustomer?

    var hasOutstanding: Bool { session.outstanding > .zero }
    var hasCustomer: Bool { session.customer != nil }
    var requiresReconciliation: Bool { lastFiscalEmission?.needsReconciliation == true }
    var validationErrors: [BillValidationError] { session.bill.validationErrors }
}

/// L'unica derivazione dei blocchi.
///
/// Capability, prontezza e azione consigliata sono viste su questa lista. Un
/// blocco che sopravvive al tentativo di eseguire l'operazione diventa il
/// ``CheckoutFailure`` corrispondente: stesso fatto, prima e dopo.
func checkoutBlockers(
    for intent: CheckoutIntent,
    in context: CheckoutBlockerContext
) -> [CheckoutBlocker] {
    var blockers: [CheckoutBlocker] = []

    // Una riconciliazione pendente ferma tutto: la RT ha stampato qualcosa che
    // il registro locale non conosce, e ogni gesto successivo lavorerebbe su un
    // conto che non si sa in che stato sia.
    if let emission = context.lastFiscalEmission, emission.needsReconciliation {
        blockers.append(.needsReconciliation(emission))
    }

    // Una carta dall'esito incerto ferma tutto quello che muove o chiude il
    // conto: il cliente può aver già pagato, e ogni altro incasso sarebbe il
    // secondo. Agganciare un nome no, non tocca il denaro.
    if let attempt = context.session.pendingTerminalPayment, intent != .attachCustomer {
        blockers.append(.terminalPaymentPending(attempt))
    }

    switch intent {
    case .attachCustomer:
        break

    case .redeemPoints:
        if !context.hasOutstanding { blockers.append(.noOutstandingAmount) }
        if !context.hasCustomer { blockers.append(.missingCustomer) }
        if context.redeemablePoints <= 0 { blockers.append(.noRedeemablePoints) }
        if !context.paymentPolicy.enables(.altro) {
            blockers.append(.paymentMethodDisabled(.altro))
        }

    case .recordPayment(let method):
        if !context.hasOutstanding { blockers.append(.noOutstandingAmount) }
        if !context.paymentPolicy.enables(method) {
            blockers.append(.paymentMethodDisabled(method))
        }

    case .enterManualElectronicReference:
        if !context.hasOutstanding { blockers.append(.noOutstandingAmount) }
        if !context.paymentPolicy.enables(.pos) {
            blockers.append(.paymentMethodDisabled(.pos))
        } else if !context.paymentPolicy.allowsManualElectronicReference {
            blockers.append(.manualElectronicPaymentDisabled)
        }

    case .adjust:
        // Dopo l'emissione l'imponibile è quello di un documento già battuto.
        if context.session.isSettlementFiscalized || context.session.isSaleFiscalized {
            blockers.append(.alreadyFiscalized(context.session.settlementFiscalKind))
        }

    case .settle:
        if !context.hasFiscalDevice { blockers.append(.fiscalDeviceMissing) }
        blockers.append(contentsOf: structuralBlockers(context))
        if context.session.isSettlementFiscalized {
            blockers.append(.alreadyFiscalized(context.session.settlementFiscalKind))
        }
        if context.hasOutstanding {
            blockers.append(.notFullyPaid(context.session.outstanding))
        }
        // La lotteria premia solo gli acquisti pagati per intero con strumenti
        // elettronici, da un euro in su: la RT rifiuterebbe il codice.
        if case .lottery = context.receiptCustomer, !context.hasOutstanding,
           context.session.bill.total < Money(cents: 100)
            || context.session.payments.contains(where: { $0.method != .pos }) {
            blockers.append(.lotteryNeedsElectronicPayment)
        }

    case .closeWithoutReceipt:
        blockers.append(contentsOf: structuralBlockers(context))
        if context.session.isSaleFiscalized {
            blockers.append(.alreadyFiscalized(
                context.session.emittedFiscalKinds.contains(.emergenza) ? .emergenza : .scontrino
            ))
        }
        if context.hasOutstanding {
            blockers.append(.notFullyPaid(context.session.outstanding))
        }

    // L'ordine è quello in cui il cassiere deve sentirseli dire: prima ciò che
    // la cassa non sa fare, poi ciò che manca al conto. Dire «aggancia un
    // cliente» a una postazione che i sospesi non li fa affatto manda a cercare
    // la causa sbagliata.
    case .suspend:
        if !context.hasFiscalDevice { blockers.append(.fiscalDeviceMissing) }
        blockers.append(contentsOf: structuralBlockers(context))
        if !context.scenario.supportsSuspendedBills {
            blockers.append(.suspendedBillsNotSupported(context.scenario))
        }
        if !context.hasCustomer { blockers.append(.missingCustomer) }
        if context.session.isSuspended { blockers.append(.alreadySuspended) }
        if context.session.isSaleFiscalized {
            blockers.append(.alreadyFiscalized(.scontrino))
        }
        if !context.hasOutstanding { blockers.append(.nothingToSuspend) }
    }

    return blockers
}

/// I blocchi che valgono per ogni emissione: un conto che non regge la
/// validazione, o che non ha niente da emettere, non produce documenti.
private func structuralBlockers(_ context: CheckoutBlockerContext) -> [CheckoutBlocker] {
    var blockers: [CheckoutBlocker] = []
    let errors = context.validationErrors
    if !errors.isEmpty { blockers.append(.invalidBill(errors)) }
    if context.session.bill.lines.isEmpty { blockers.append(.emptyBill) }
    return blockers
}

/// Ogni intenzione che una cassa può avere, per le viste che devono
/// riassumerle tutte.
///
/// I metodi sono elencati per intero, `.altro` compreso: è quello con cui si
/// registra un riscatto punti, e ometterlo lasciava il suo blocco fuori dai
/// motivi che una schermata sa mostrare.
let checkoutIntents: [CheckoutIntent] = [
    .attachCustomer,
    .redeemPoints,
    .recordPayment(.contanti),
    .recordPayment(.pos),
    .recordPayment(.buonoPasto),
    .recordPayment(.altro),
    .enterManualElectronicReference,
    .adjust,
    .settle,
    .suspend,
]

extension CheckoutBlocker {
    /// Lo stesso fatto, detto a operazione tentata.
    ///
    /// Un blocco che si vede prima — il pulsante spento, il motivo elencato — e
    /// che sopravvive al tentativo dev'essere lo **stesso** valore, altrimenti la
    /// cassa spiega il rifiuto con parole diverse da quelle con cui aveva
    /// spiegato l'impedimento.
    var checkoutFailure: CheckoutFailure {
        switch self {
        case .noOutstandingAmount:
            .checkout(.noOutstandingAmount)
        case .paymentMethodDisabled(let method):
            .paymentMethodDisabled(method)
        case .manualElectronicPaymentDisabled:
            .manualElectronicPaymentDisabled
        case .missingCustomer:
            .checkout(.noCustomer)
        case .alreadySuspended:
            .checkout(.alreadySuspended)
        case .suspendedBillsNotSupported(let scenario):
            .checkout(.suspendedBillsNotSupported(scenario))
        case .emptyBill:
            .checkout(.emptyBill)
        case .invalidBill(let errors):
            .validation(.invalidBill(errors))
        case .notFullyPaid(let missing):
            .checkout(.notFullyPaid(missing: missing))
        case .nothingToSuspend:
            .checkout(.nothingToSuspend)
        case .noRedeemablePoints:
            .loyalty("no-redeemable-points")
        case .alreadyFiscalized(let kind):
            .checkout(.alreadyFiscalized(kind))
        case .needsReconciliation(let emission):
            .checkout(.needsReconciliation(emission))
        case .terminalPaymentPending(let attempt):
            .terminalPaymentPending(attempt)
        case .fiscalDeviceMissing:
            .fiscalDeviceMissing
        case .lotteryNeedsElectronicPayment:
            .lotteryNeedsElectronicPayment
        }
    }
}
