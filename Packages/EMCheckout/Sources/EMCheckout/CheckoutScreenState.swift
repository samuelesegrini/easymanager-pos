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
struct CheckoutScreenState {
    let session: CheckoutSession
    let phase: CheckoutPhase
    let scenario: CheckoutScenario
    let capabilities: CheckoutCapabilities
    let registerSummary: CheckoutRegisterSummary
    let recommendedAction: CheckoutActionRecommendation
    let settlementReadiness: CheckoutReadiness
    let suspensionReadiness: CheckoutReadiness
    let recoveryActions: [CheckoutRecoveryAction]
    let repairSuggestions: [CheckoutRepairSuggestion]
    let cashTenderSuggestions: [CheckoutTenderSuggestion]
    let redeemablePoints: Int
    let canVoidLastPayment: Bool
    let hasPayments: Bool
    let sessionLockStatus: CheckoutSessionLockStatus
    let operatorNotes: [CheckoutOperatorNote]
    let offlineCommands: [CheckoutOfflineCommand]
    let eventLog: [CheckoutEvent]
    let errorMessage: String?
    let maximumVoucherCount: Int
    /// Sconto attualmente applicato al conto, `.zero` quando non ce n'e'.
    let discount: Money
    /// Sconto massimo che questa postazione lascia applicare.
    let maximumDiscount: Money
    /// Mancia gia' registrata su questo conto. Non entra nel residuo.
    let tip: Money
    /// `false` quando lo store non sa applicare sconti ne' registrare mance.
    let supportsAdjustments: Bool
    /// `false` quando la cassa nasconde lock, note, coda offline e log eventi.
    let showsOperatorDiagnostics: Bool

    var bill: Bill { session.bill }
    var outstanding: Money { session.outstanding }
    var customer: CustomerPoints? { session.customer }
    var isSuspended: Bool { session.isSuspended }
}

extension CheckoutModel {
    /// Costruisce lo stato di render leggendo il modello **una volta sola**.
    ///
    /// `operationalSnapshot` calcola già capability, readiness, cassa,
    /// raccomandazione e recovery in un colpo: qui si riusa quello invece di
    /// richiedere di nuovo ciascun pezzo.
    var screenState: CheckoutScreenState {
        let snapshot = operationalSnapshot
        return CheckoutScreenState(
            session: snapshot.session,
            phase: phase,
            scenario: snapshot.scenario,
            capabilities: snapshot.capabilities,
            registerSummary: snapshot.registerSummary,
            recommendedAction: snapshot.recommendedAction,
            settlementReadiness: snapshot.settlementReadiness,
            suspensionReadiness: snapshot.suspensionReadiness,
            recoveryActions: snapshot.recoveryActions,
            repairSuggestions: lastFailure.map {
                checkoutRepairSuggestions(for: $0, availableMethods: snapshot.capabilities.availablePaymentMethods)
            } ?? checkoutRepairSuggestions(for: snapshot),
            cashTenderSuggestions: checkoutTenderSuggestions(
                method: .contanti,
                outstanding: snapshot.session.outstanding,
                policy: configuration.paymentPolicy
            ),
            redeemablePoints: redeemablePoints,
            canVoidLastPayment: canVoidLastPayment,
            hasPayments: !payments.isEmpty,
            sessionLockStatus: sessionLockStatus,
            operatorNotes: operatorNotes,
            offlineCommands: offlineCommands,
            eventLog: eventLog,
            errorMessage: lastError,
            maximumVoucherCount: configuration.maximumVoucherCount,
            discount: snapshot.session.bill.discount,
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
    var attachCustomer: (CustomerPoints?) -> Void = { _ in }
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
    var addOperatorNote: (String) -> Bool = { _ in false }
    var clearOfflineCommands: (Set<UUID>) -> Void = { _ in }
    var settle: () async throws -> Void = {}
    var suspend: () async throws -> Void = {}
    var settlementPreview: () throws -> CheckoutFiscalPreview? = { nil }
    var suspensionPreview: () throws -> CheckoutFiscalPreview? = { nil }

    static func live(_ model: CheckoutModel, scanCard: @escaping () async -> Void,
                     settle: @escaping () async throws -> Void,
                     suspend: @escaping () async throws -> Void) -> CheckoutActions {
        CheckoutActions(
            load: { await model.load() },
            attachCustomer: { model.attachCustomer($0) },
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
            addOperatorNote: { model.addOperatorNote($0) != nil },
            clearOfflineCommands: { model.removeOfflineCommands(withIDs: $0) },
            settle: settle,
            suspend: suspend,
            settlementPreview: { try model.previewSettlementReceipt() },
            suspensionPreview: { try model.previewSuspensionReceipt() }
        )
    }
}
