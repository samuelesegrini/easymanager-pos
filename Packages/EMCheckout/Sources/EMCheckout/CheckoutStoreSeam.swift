public import Foundation
public import EMLoyalty

/// La seam della cassa: cosa un archivio deve saper fare perché una
/// postazione possa incassare, e cosa può dichiarare di saper fare in più.

public struct CheckoutStoreCapabilities: OptionSet, Sendable, Equatable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Sa annullare un pagamento locale non ancora fiscalizzato.
    public static let paymentReversal = CheckoutStoreCapabilities(rawValue: 1 << 0)
    /// Sa applicare sconti di conto e registrare mance.
    public static let cashierAdjustments = CheckoutStoreCapabilities(rawValue: 1 << 1)

    /// Sa ricordare i pagamenti mandati al POS prima di conoscerne l'esito.
    public static let terminalAttempts = CheckoutStoreCapabilities(rawValue: 1 << 2)

    public static let none: CheckoutStoreCapabilities = []
}

/// Registra incassi, documenti fiscali e stato dell'ordine.

public protocol CheckoutOrderDataStore: Sendable {
    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData
}

/// Com'è andato l'invio telematico di un documento.
///
/// Le tre parti viaggiavano separate — stato, dettaglio, risposta grezza — e
/// separate si potevano registrare incoerenti fra loro. Sono un fatto solo.

public protocol CheckoutPaymentDataStore: Sendable {
    /// Cosa questo store sa fare oltre a incassare.
    ///
    /// Il default è «solo incassare»: un banco veloce che non fa né sconti né
    /// annulli non deve scrivere niente, e non si ritrova capability che non ha.
    var storeCapabilities: CheckoutStoreCapabilities { get }

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment]
    func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID
    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure)
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure)
    func recordFiscalDocument(
        _ document: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID
    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [FiscalDocument]
}

/// Persistenza opzionale per gli impianti che sanno annullare un pagamento
/// locale prima dell'emissione fiscale.
public protocol CheckoutPaymentReversalDataStore: CheckoutPaymentDataStore {
    func voidPayment(id: UUID, orderId: UUID, staffId: UUID?) async throws(CheckoutDataFailure)
}

/// Persistenza opzionale per le rettifiche di cassa: sconto di conto e mancia.
///
/// È opzionale come l'annullo dei pagamenti, e per la stessa ragione: un banco
/// veloce può non fare né sconti né mance, e non deve essere costretto a
/// implementarli per incassare. Il modello espone le due operazioni solo quando
/// lo store le supporta.
///
/// I due importi vivono insieme in un solo protocollo perché sono la stessa
/// famiglia di gesto — il cassiere corregge il dovuto — ma davanti al fisco sono
/// opposti: lo sconto abbatte l'imponibile e finisce sul documento commerciale,
/// la mancia non è un corrispettivo e non ci deve comparire mai.
public protocol CheckoutCashierAdjustmentDataStore: CheckoutPaymentDataStore {
    /// Applica uno sconto all'intero conto, `0` per rimuoverlo.
    ///
    /// Deve renderlo noto anche a chi calcola il dovuto lato server: uno sconto
    /// che vive solo in cassa lascia l'ordine aperto per sempre.
    func applyDiscount(
        orderId: UUID,
        discountCents: Int,
        staffId: UUID?,
        reason: String?
    ) async throws(CheckoutDataFailure)
    /// Registra una mancia, che **non** è un pagamento del conto.
    ///
    /// Chi implementa questo metodo si impegna a tenerla fuori dai `payments`:
    /// quelli devono pareggiare il totale fiscale, e una mancia lì dentro fa
    /// rifiutare l'emissione alla RT.
    func recordTip(
        orderId: UUID,
        amountCents: Int,
        staffId: UUID?
    ) async throws(CheckoutDataFailure)
}

/// Persistenza opzionale dei pagamenti mandati al POS.
///
/// Serve a far sopravvivere un esito incerto all'app che si chiude e a farlo
/// vedere dalle altre postazioni. Senza, il modello lo ricorda solo finché vive.
public protocol CheckoutTerminalAttemptDataStore: CheckoutPaymentDataStore {
    /// Il tentativo ancora aperto su un conto, se c'è.
    func openTerminalAttempt(
        orderId: UUID
    ) async throws(CheckoutDataFailure) -> CheckoutTerminalAttempt?
    /// Annota il tentativo. Si chiama **prima** di mandare l'importo.
    ///
    /// Deve fallire con ``CheckoutDataFailure/paymentTerminalBusy`` se sullo
    /// stesso terminale o sullo stesso conto ce n'è già uno aperto.
    func beginTerminalAttempt(
        _ attempt: CheckoutTerminalAttempt,
        staffId: UUID?
    ) async throws(CheckoutDataFailure)
    /// Scrive com'è finito.
    ///
    /// Con ``CheckoutTerminalResolution/approved(reference:)`` registra anche
    /// l'incasso, nella stessa transazione, e deve poter essere ripetuta senza
    /// registrarne un secondo. Fallisce con
    /// ``CheckoutDataFailure/duplicatePaymentReference`` se quell'operazione del
    /// terminale ha già pagato qualcos'altro.
    func closeTerminalAttempt(
        id: UUID,
        resolution: CheckoutTerminalResolution,
        staffId: UUID?,
        customerId: UUID?
    ) async throws(CheckoutDataFailure)
}

/// Le operazioni di fedeltà usate dalla cassa.
public protocol CheckoutLoyaltyDataStore: Sendable {
    func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints?
    func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints?
    func settings() async throws(CheckoutDataFailure) -> LoyaltySettings
    /// Scala i punti **e** registra lo sconto come pagamento, in un atto solo.
    ///
    /// I due passi devono vivere o morire insieme. Separati — punti scalati qui,
    /// pagamento registrato da un'altra chiamata — una caduta di rete fra i due
    /// lascia il cliente senza punti e il conto senza sconto, e non c'e' quadratura
    /// di cassa che lo mostri: il conto e' rimasto intero e verra' pagato per
    /// intero. Chi implementa questo metodo si impegna a rendere i due passi
    /// atomici; chi non puo' garantirlo non dovrebbe conformarsi.
    /// - Returns: Lo sconto registrato, in centesimi.
    func redeemAsPayment(
        customerId: UUID,
        orderId: UUID,
        points: Int,
        staffId: UUID?
    ) async throws(CheckoutDataFailure) -> Int
}

public extension CheckoutPaymentDataStore {
    /// Solo incassare, finché lo store non dice altro.
    var storeCapabilities: CheckoutStoreCapabilities { .none }
}

public extension CheckoutPaymentReversalDataStore {
    var storeCapabilities: CheckoutStoreCapabilities { .paymentReversal }
}

public extension CheckoutCashierAdjustmentDataStore {
    var storeCapabilities: CheckoutStoreCapabilities { .cashierAdjustments }
}

public extension CheckoutTerminalAttemptDataStore {
    var storeCapabilities: CheckoutStoreCapabilities { .terminalAttempts }
}

// Uno store che sa fare **più di una** di queste cose deve dichiararlo per esteso:
//
//     var storeCapabilities: CheckoutStoreCapabilities { [.paymentReversal, .cashierAdjustments] }
//
// Senza, il compilatore non sa quale default scegliere e lo dice. È il
// comportamento voluto: due capability sono due promesse, e vanno fatte.


extension CheckoutPaymentDataStore {
    /// Lo store delle rettifiche, **se** lo dichiara.
    ///
    /// La dichiarazione comanda sulla conformità: uno store che si conforma
    /// senza dichiararsi resta senza rettifiche, ed è la risposta giusta —
    /// altrimenti la capability tornerebbe a essere una cosa che si scopre.
    var resolvedAdjustments: (any CheckoutCashierAdjustmentDataStore)? {
        guard storeCapabilities.contains(.cashierAdjustments) else { return nil }
        return self as? any CheckoutCashierAdjustmentDataStore
    }

    /// Lo store dei tentativi sul POS, se lo dichiara.
    var resolvedTerminalAttempts: (any CheckoutTerminalAttemptDataStore)? {
        guard storeCapabilities.contains(.terminalAttempts) else { return nil }
        return self as? any CheckoutTerminalAttemptDataStore
    }

    /// Lo store degli annulli, se lo dichiara.
    var resolvedReversals: (any CheckoutPaymentReversalDataStore)? {
        guard storeCapabilities.contains(.paymentReversal) else { return nil }
        return self as? any CheckoutPaymentReversalDataStore
    }
}
