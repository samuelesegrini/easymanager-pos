internal import Foundation
internal import EMCore
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

/// Tutto quello che serve a disegnare la cassa una volta sola.
///
/// Le sezioni ricevono fette di questo valore invece del modello vivo, e il
/// motivo è il riuso: una sezione che dipende dalla classe `@Observable` non si
/// può disegnare da uno snapshot — niente preview senza Supabase, niente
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
struct CheckoutState {
    let session: CheckoutSession
    let phase: CheckoutPhase
    let scenario: CheckoutScenario
    let capabilities: CheckoutCapabilities
    let registerSummary: CheckoutRegisterSummary
    let recommendedAction: CheckoutActionRecommendation
    let settlementReadiness: CheckoutReadiness
    let suspensionReadiness: CheckoutReadiness
    let recoveryActions: [CheckoutRecoveryAction]
    let cashTenderSuggestions: [CheckoutTenderSuggestion]
    let redeemablePoints: Int
    let canVoidLastPayment: Bool
    let hasPayments: Bool
    let eventLog: [CheckoutEvent]
    /// L'ultimo fallimento, se l'ultima operazione è caduta.
    let lastFailure: CheckoutFailure?
    let maximumVoucherCount: Int
    /// Sconto attualmente applicato al conto, `.zero` quando non ce n'e'.
    let discount: Money
    /// Sconto massimo che questa postazione lascia applicare.
    let maximumDiscount: Money
    /// Mancia gia' registrata su questo conto. Non entra nel residuo.
    let tip: Money
    /// `false` quando lo store non sa applicare sconti ne' registrare mance.
    let supportsAdjustments: Bool
    /// `false` quando la cassa nasconde il log eventi.
    let showsOperatorDiagnostics: Bool

    var bill: Bill { session.bill }
    var outstanding: Money { session.outstanding }
    var customer: CustomerPoints? { session.customer }
    var isSuspended: Bool { session.isSuspended }

    /// Il messaggio dell'ultimo fallimento, per chi lo mostra.
    var errorMessage: String? { lastFailure?.displayMessage }

    /// I recuperi da proporre: quelli dell'ultimo errore se ce n'è uno, quelli
    /// dello stato corrente altrimenti. Deriva da questo stesso valore, invece
    /// di essere calcolato fuori e portato dentro.
    var repairSuggestions: [CheckoutRepairSuggestion] {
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
    var state: CheckoutState {
        let session = session
        let capabilities = checkoutCapabilities(
            for: session,
            redeemablePoints: redeemablePoints,
            scenario: configuration.scenario,
            paymentPolicy: configuration.paymentPolicy,
            lastFiscalEmission: lastFiscalEmission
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
            showsOperatorDiagnostics: configuration.showsOperatorDiagnostics
        )
    }
}

/// Le azioni che la cassa può eseguire, staccate da chi le implementa.
///
/// Le sezioni chiamano queste closure invece di parlare al modello: così la
/// stessa vista serve il flusso reale, una preview con fixture o un test che
/// registra le chiamate senza toccare Supabase, RT o POS.
///
/// Isolato al main actor perche' ci vivono le viste e il modello: e' il posto in
/// cui queste closure vengono create e chiamate, sempre.
@MainActor
struct CheckoutActions {
    var load: () async -> Void = {}
    var attachCustomer: (CustomerPoints?) async -> Void = { _ in }
    var scanCard: () async -> Void = {}
    var redeem: (Int) async -> Void = { _ in }
    var takeCash: (Money) async -> Void = { _ in }
    var takeElectronic: (Money, String?) async -> Void = { _, _ in }
    var takeRemainingCash: (Money?) async -> Void = { _ in }
    var takeRemainingElectronic: (String?) async -> Void = { _ in }
    var takeVoucher: (Money, Int) async -> Void = { _, _ in }
    var voidLastPayment: () async -> Void = {}
    var applyDiscount: (Money, String?) async -> Void = { _, _ in }
    var recordTip: (Money) async -> Void = { _ in }
    var settle: () async throws -> Void = {}
    var suspend: () async throws -> Void = {}
    var settlementPreview: () throws -> CheckoutFiscalPreview? = { nil }
    var suspensionPreview: () throws -> CheckoutFiscalPreview? = { nil }

    static func live(_ model: CheckoutModel, scanCard: @escaping () async -> Void,
                     settle: @escaping () async throws -> Void,
                     suspend: @escaping () async throws -> Void) -> CheckoutActions {
        CheckoutActions(
            load: { await model.load() },
            attachCustomer: { await model.attachCustomer($0) },
            scanCard: scanCard,
            redeem: { await model.redeem(points: $0) },
            takeCash: { await model.takeCash($0) },
            takeElectronic: { await model.takeElectronic($0, manualReference: $1) },
            takeRemainingCash: { await model.takeRemainingCash(tendered: $0) },
            takeRemainingElectronic: { await model.takeRemainingElectronic(manualReference: $0) },
            takeVoucher: { await model.takeVoucher(value: $0, count: $1) },
            voidLastPayment: { await model.voidLastPayment() },
            applyDiscount: { await model.applyDiscount($0, reason: $1) },
            recordTip: { await model.recordTip($0) },
            settle: settle,
            suspend: suspend,
            settlementPreview: { try model.previewSettlementReceipt() },
            suspensionPreview: { try model.previewSuspensionReceipt() }
        )
    }
}
