public import Foundation
public import EMCore

/// Reads the order data needed to build a checkout bill.
public protocol CheckoutOrderDataStore: Sendable {
    func order(id: UUID) async throws -> Order
    func lines(orderId: UUID) async throws -> [OrderLine]
}

/// Persists payments and fiscal checkout state.
public protocol CheckoutPaymentDataStore: Sendable {
    func payments(orderId: UUID) async throws -> [Payment]
    func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws -> UUID
    func stampFiscalDocument(orderId: UUID, document: String) async throws
    func suspendOrder(orderId: UUID, customerId: UUID) async throws
    func recordFiscalDocument(
        kind: FiscalDocumentKind,
        orderId: UUID?,
        parentDocumentId: UUID?,
        docNumber: String?,
        totalCents: Int,
        transmissionStatus: TransmissionStatus,
        transmissionDetail: String?,
        rawResponse: String?,
        staffId: UUID?
    ) async throws -> UUID
    func fiscalDocuments(orderId: UUID) async throws -> [FiscalDocument]
}

/// Optional checkout persistence for installations that can void local payments
/// before fiscal emission.
public protocol CheckoutPaymentReversalDataStore: CheckoutPaymentDataStore {
    func voidPayment(id: UUID, orderId: UUID, staffId: UUID?) async throws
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
    ) async throws

    /// Registra una mancia, che **non** è un pagamento del conto.
    ///
    /// Chi implementa questo metodo si impegna a tenerla fuori dai `payments`:
    /// quelli devono pareggiare il totale fiscale, e una mancia lì dentro fa
    /// rifiutare l'emissione alla RT.
    func recordTip(orderId: UUID, amountCents: Int, staffId: UUID?) async throws
}

/// Provides the loyalty operations used by checkout.
public protocol CheckoutLoyaltyDataStore: Sendable {
    func byCard(_ code: String) async throws -> CustomerPoints?
    func byId(_ id: UUID) async throws -> CustomerPoints?
    func settings() async throws -> LoyaltySettings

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
    ) async throws -> Int
}

extension OrderRepository: CheckoutOrderDataStore {}
extension CheckoutRepository: CheckoutPaymentDataStore {}
extension CheckoutRepository: CheckoutCashierAdjustmentDataStore {}
extension LoyaltyRepository: CheckoutLoyaltyDataStore {}
