internal import Foundation
public import EMMoney
public import EMLoyalty

/// Tutto quello che serve a disegnare la cassa una volta sola.
///
/// Le sezioni ricevono fette di questo valore invece del modello vivo, e il
/// motivo è il riuso: una sezione che dipende dalla classe `@Observable` non si
/// può disegnare da uno snapshot — niente preview legate a un backend, niente
/// customer display su una scena separata, niente test di sola vista. Questo è
/// il motivo che regge da solo, ed è verificabile aprendo una preview.
///
/// C'è anche un effetto sul costo di render, ed è bene dire cosa si sa e cosa
/// no. Le proiezioni del modello — `capabilities`, `settlementReadiness`,
/// `registerSummary` — sono proprietà **calcolate**: ognuna ricostruisce la
/// sessione, riscorre i pagamenti e alloca l'elenco dei motivi di blocco, a ogni
/// lettura. Raggrupparle qui garantisce che un passaggio di `body` le valuti una
/// volta invece di una per ogni sezione che le legge. Quanto valga in pratica
/// **non è stato misurato**: nessun profilo è stato preso, e senza quello il
/// guadagno resta un'aspettativa ragionata, non un numero.
public struct CheckoutState {
    public let session: CheckoutSession
    public let phase: CheckoutPhase
    public let scenario: CheckoutScenario
    public let capabilities: CheckoutCapabilities
    public let registerSummary: CheckoutRegisterSummary
    public let recommendedAction: CheckoutActionRecommendation
    public let settlementReadiness: CheckoutReadiness
    public let suspensionReadiness: CheckoutReadiness
    public let recoveryActions: [CheckoutRecoveryAction]
    public let cashTenderSuggestions: [CheckoutTenderSuggestion]
    public let redeemablePoints: Int
    public let canVoidLastPayment: Bool
    public let hasPayments: Bool
    public let eventLog: [CheckoutEvent]
    /// L'ultimo fallimento, se l'ultima operazione è caduta.
    public let lastFailure: CheckoutFailure?
    public let maximumVoucherCount: Int
    /// Sconto attualmente applicato al conto, `.zero` quando non ce n'e'.
    public let discount: Money
    /// Sconto massimo che questa postazione lascia applicare.
    public let maximumDiscount: Money
    /// Mancia gia' registrata su questo conto. Non entra nel residuo.
    public let tip: Money
    /// `false` quando lo store non sa applicare sconti ne' registrare mance.
    public let supportsAdjustments: Bool
    /// `false` quando la cassa nasconde il log eventi.
    public let showsOperatorDiagnostics: Bool
    /// I terminali fra cui scegliere, e quello scelto.
    public let terminalChoices: [CheckoutTerminalChoice]
    public let selectedTerminalID: String?
    /// Che cosa ha risposto il POS all'ultima verifica.
    public let terminalFinding: CheckoutTerminalFinding?
    /// Il codice da stampare sullo scontrino.
    public let receiptCustomer: CheckoutReceiptCustomer?
    /// `true` quando il conto è pagato e si può chiudere senza scontrino.
    public let canCloseWithoutReceipt: Bool
    /// `true` dopo una stampa senza risposta: il documento può essere uscito.
    public let fiscalOutcomeUnknown: Bool

    public var pendingTerminalPayment: CheckoutTerminalAttempt? { session.pendingTerminalPayment }
    public var bill: Bill { session.bill }
    public var outstanding: Money { session.outstanding }
    public var customer: CustomerPoints? { session.customer }
    public var isSuspended: Bool { session.isSuspended }

    /// I recuperi da proporre: quelli dell'ultimo errore se ce n'è uno, quelli
    /// dello stato corrente altrimenti. Deriva da questo stesso valore, invece
    /// di essere calcolato fuori e portato dentro.
    public var repairSuggestions: [CheckoutRepairSuggestion] {
        if let lastFailure {
            return checkoutRepairSuggestions(
                for: lastFailure,
                availableMethods: capabilities.availablePaymentMethods
            )
        }
        return checkoutRepairSuggestions(for: self)
    }
}

extension CheckoutModel {
    /// Lo stato del conto, derivato dal modello **una volta sola**.
    ///
    /// Era due valori: uno «operativo» e uno «di render», e il secondo
    /// ricopiava il primo campo per campo. Esistevano entrambi solo per
    /// ri-raggruppare ciò che era sparso fra dodici proprietà calcolate.
    public var state: CheckoutState {
        let session = session
        let capabilities = checkoutCapabilities(
            for: session,
            redeemablePoints: redeemablePoints,
            scenario: configuration.scenario,
            paymentPolicy: configuration.paymentPolicy,
            lastFiscalEmission: lastFiscalEmission,
            hasFiscalDevice: configuration.hasFiscalDevice
        )
        return CheckoutState(
            session: session,
            phase: phase,
            scenario: configuration.scenario,
            capabilities: capabilities,
            registerSummary: checkoutRegisterSummary(for: session, lastChangeDue: lastChangeDue),
            recommendedAction: checkoutRecommendedAction(
                for: session,
                capabilities: capabilities,
                scenario: configuration.scenario,
                lastFiscalEmission: lastFiscalEmission,
                completionPreference: configuration.orchestrationPolicy.completionPreference
            ),
            settlementReadiness: CheckoutReadiness(
                issues: checkoutBlockers(for: .settle, in: blockerContext)
            ),
            suspensionReadiness: CheckoutReadiness(
                issues: checkoutBlockers(for: .suspend, in: blockerContext)
            ),
            recoveryActions: checkoutRecoveryActions(for: lastFiscalEmission),
            cashTenderSuggestions: checkoutTenderSuggestions(
                method: .contanti,
                outstanding: session.outstanding,
                policy: configuration.paymentPolicy
            ),
            redeemablePoints: redeemablePoints,
            canVoidLastPayment: canVoidLastPayment,
            hasPayments: !payments.isEmpty,
            eventLog: eventLog,
            lastFailure: lastFailure,
            maximumVoucherCount: configuration.maximumVoucherCount,
            discount: session.bill.discount,
            maximumDiscount: maximumApplicableDiscount,
            tip: tip,
            supportsAdjustments: supportsCashierAdjustments,
            showsOperatorDiagnostics: configuration.showsOperatorDiagnostics,
            terminalChoices: terminalChoices,
            selectedTerminalID: selectedTerminalID,
            terminalFinding: terminalFinding,
            receiptCustomer: receiptCustomer,
            canCloseWithoutReceipt: canCloseWithoutReceipt,
            fiscalOutcomeUnknown: fiscalOutcomeUnknown
        )
    }
}

/// Le azioni che la cassa può eseguire, staccate da chi le implementa.
///
/// Le sezioni chiamano queste closure invece di parlare al modello: così la
/// stessa vista serve il flusso reale, una preview con fixture o un test che
/// registra le chiamate senza toccare persistenza, RT o POS.
///
/// Isolato al main actor perche' ci vivono le viste e il modello: e' il posto in
/// cui queste closure vengono create e chiamate, sempre.
@MainActor
public struct CheckoutActions {
    /// L'unico ingresso: un comando, e chi lo esegue.
    public var run: (CheckoutCommand) async throws -> Void
    public var settlementPreview: () throws -> CheckoutFiscalPreview?
    public var suspensionPreview: () throws -> CheckoutFiscalPreview?

    public init(
        run: @escaping (CheckoutCommand) async throws -> Void = { _ in },
        settlementPreview: @escaping () throws -> CheckoutFiscalPreview? = { nil },
        suspensionPreview: @escaping () throws -> CheckoutFiscalPreview? = { nil }
    ) {
        self.run = run
        self.settlementPreview = settlementPreview
        self.suspensionPreview = suspensionPreview
    }

    public static func live(_ model: CheckoutModel, scanCard: @escaping () async -> Void,
                     settle: @escaping () async throws -> Void,
                     suspend: @escaping () async throws -> Void) -> CheckoutActions {
        CheckoutActions(
            run: { command in
                switch command {
                case .load: await model.load()
                case .attachCustomer(let customer): await model.attachCustomer(customer)
                case .scanCard: await scanCard()
                case .redeem(let points): await model.redeem(points: points)
                case .takeCash(let amount): await model.takeCash(amount)
                case .takeRemainingCash(let tendered):
                    await model.takeRemainingCash(tendered: tendered)
                case .takeElectronic(let amount, let reference):
                    await model.takeElectronic(amount, manualReference: reference)
                case .takeRemainingElectronic(let reference):
                    await model.takeRemainingElectronic(manualReference: reference)
                case .takeVoucher(let value, let count):
                    await model.takeVoucher(value: value, count: count)
                case .selectTerminal(let id): model.selectTerminal(id: id)
                case .verifyTerminalPayment: await model.verifyPendingTerminalPayment()
                case .resolveTerminalPayment(let decision):
                    await model.resolvePendingTerminalPayment(decision)
                case .setReceiptCustomer(let customer): model.setReceiptCustomer(customer)
                case .closeWithoutReceipt(let reason):
                    try await model.closeWithoutReceipt(reason: reason)
                case .recordPrintedReceipt(let number):
                    try await model.recordPrintedReceipt(documentNumber: number)
                case .voidLastPayment: await model.voidLastPayment()
                case .applyDiscount(let amount, let reason):
                    await model.applyDiscount(amount, reason: reason)
                case .recordTip(let amount): await model.recordTip(amount)
                case .settle: try await settle()
                case .suspend: try await suspend()
                }
            },
            settlementPreview: { try model.previewSettlementReceipt() },
            suspensionPreview: { try model.previewSuspensionReceipt() }
        )
    }
}
