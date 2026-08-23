public import Foundation
public import EMCore
public import EMHardwareKit
public import EMFiscalIT
public import EMMoney

/// A coherent checkout read of one order and its authoritative lines.
public struct CheckoutBillData: Sendable, Equatable {
    public let order: Order
    public let lines: [OrderLine]

    public init(order: Order, lines: [OrderLine]) {
        self.order = order
        self.lines = lines
    }

    init(_ bill: OrderBill) {
        self.init(order: bill.order, lines: bill.lines)
    }
}

/// Stable persistence failures owned by the checkout feature.
public enum CheckoutDataFailure: Error, Sendable, Equatable {
    case cancelled
    case mutationMayHaveCommitted(String?)
    case connectivity(String?)
    case unauthenticated
    case forbidden
    case rejected(String)
    case invalidResponse(String)
    case backend(String)

    public var mutationDisposition: MutationDisposition {
        if case .mutationMayHaveCommitted = self { return .mayHaveCommitted }
        return .notSent
    }

    public var diagnosticDetail: String? {
        switch self {
        case .cancelled:
            "cancelled"
        case .mutationMayHaveCommitted(let detail), .connectivity(let detail):
            detail
        case .unauthenticated:
            "unauthenticated"
        case .forbidden:
            "forbidden"
        case .rejected(let detail), .invalidResponse(let detail), .backend(let detail):
            detail
        }
    }

    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.notSent):
            self = .cancelled
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode ?? "connectivity")
        case .connectivity(let failure):
            self = .connectivity(failure.diagnosticCode)
        case .unauthenticated:
            self = .unauthenticated
        case .forbidden:
            self = .forbidden
        case .configuration(let failure):
            self = .backend(String(describing: failure))
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .notFound(let reference):
            self = .rejected("not-found:\(reference.kind)")
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .invalidResponse(let failure):
            self = .invalidResponse(failure.diagnosticCode)
        case .backend(let failure):
            self = .backend(failure.diagnosticCode ?? failure.operation)
        }
    }
}

/// Legge il conto da incassare in una lettura sola.
///
/// Righe e ordine arrivano insieme perché il dovuto è righe **più**
/// `covers × cover_charge_cents`: un'implementazione che le legge in due
/// momenti può servire un totale che non è mai esistito.
public protocol CheckoutOrderDataStore: Sendable {
    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData
}

/// Com'è andato l'invio telematico di un documento.
///
/// Le tre parti viaggiavano separate — stato, dettaglio, risposta grezza — e
/// separate si potevano registrare incoerenti fra loro. Sono un fatto solo.
public struct CheckoutTransmissionOutcome: Sendable, Equatable {
    public let status: TransmissionStatus
    /// L'esito leggibile, per chi deve capire cosa è successo.
    public let detail: String?
    /// La risposta della RT così com'è arrivata, per la diagnostica.
    public let rawResponse: String?

    public init(status: TransmissionStatus, detail: String? = nil, rawResponse: String? = nil) {
        self.status = status
        self.detail = detail
        self.rawResponse = rawResponse
    }

    /// L'esito come lo racconta la RT.
    ///
    /// La conversione sta qui e non nei chiamanti: uno stato che la RT non sa
    /// nominare è `.sconosciuto`, e chi lo mappa per conto proprio prima o poi
    /// sceglie un default diverso.
    public init(_ outcome: FiscalOutcome) {
        self.init(
            status: TransmissionStatus(rawValue: outcome.transmission.rawValue) ?? .sconosciuto,
            detail: outcome.transmissionDetail,
            rawResponse: outcome.rawResponse
        )
    }
}

/// Un incasso da registrare, nel vocabolario della cassa.
///
/// Erano sette parametri nell'ordine delle colonne del database: chi
/// implementava lo store leggeva la firma e imparava lo schema, non il gesto.
public struct CheckoutPaymentIntake: Sendable, Equatable {
    public let orderID: UUID
    public let method: PaymentMethodDB
    public let amount: Money
    /// Il riferimento della transazione POS, quando elettronico.
    public let posReference: String?
    /// Il documento fiscale a cui l'incasso è già legato, se c'è.
    public let fiscalDocument: String?
    public let staffID: UUID?
    public let customerID: UUID?

    public init(
        orderID: UUID,
        method: PaymentMethodDB,
        amount: Money,
        posReference: String? = nil,
        fiscalDocument: String? = nil,
        staffID: UUID? = nil,
        customerID: UUID? = nil
    ) {
        self.orderID = orderID
        self.method = method
        self.amount = amount
        self.posReference = posReference
        self.fiscalDocument = fiscalDocument
        self.staffID = staffID
        self.customerID = customerID
    }
}

/// Un documento fiscale da mettere nel registro.
public struct CheckoutFiscalRecord: Sendable, Equatable {
    public let kind: FiscalDocumentKind
    public let orderID: UUID?
    /// Il documento rettificato o richiamato, per resi e saldi di sospesi.
    public let parentDocumentID: UUID?
    /// Il numero che la RT ha assegnato.
    public let docNumber: String?
    public let total: Money
    public let transmission: CheckoutTransmissionOutcome
    public let staffID: UUID?

    public init(
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID? = nil,
        docNumber: String?,
        total: Money,
        transmission: CheckoutTransmissionOutcome,
        staffID: UUID? = nil
    ) {
        self.kind = kind
        self.orderID = orderID
        self.parentDocumentID = parentDocumentID
        self.docNumber = docNumber
        self.total = total
        self.transmission = transmission
        self.staffID = staffID
    }
}

/// Cosa uno store di cassa sa fare, oltre a incassare.
///
/// Era una domanda che il modello poneva con un `as?` a tempo di esecuzione:
/// un adapter non aveva modo di **dichiarare** cosa supporta, e chi ne scriveva
/// uno nuovo scopriva la risposta solo vedendo un pulsante spento. Adesso è un
/// valore, e conformarsi al protocollo senza dirlo non basta più.
public struct CheckoutStoreCapabilities: OptionSet, Sendable, Equatable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Sa annullare un pagamento locale non ancora fiscalizzato.
    public static let paymentReversal = CheckoutStoreCapabilities(rawValue: 1 << 0)
    /// Sa applicare sconti di conto e registrare mance.
    public static let cashierAdjustments = CheckoutStoreCapabilities(rawValue: 1 << 1)

    public static let none: CheckoutStoreCapabilities = []
}

/// Registra incassi, documenti fiscali e stato dell'ordine.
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

public struct EMCoreCheckoutOrderData: CheckoutOrderDataStore {
    private let orders: Orders

    public init(orders: Orders) { self.orders = orders }

    public func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        do {
            return CheckoutBillData(try await orders.bill(orderID: orderID))
        } catch {
            throw CheckoutDataFailure(error)
        }
    }
}

public struct EMCoreCheckoutPaymentData: CheckoutCashierAdjustmentDataStore {
    private let checkout: CheckoutLedger

    public init(checkout: CheckoutLedger) { self.checkout = checkout }

    public func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] {
        try await translate { try await checkout.payments(orderId: orderId) }
    }

    /// Traduce l'incasso della cassa nelle colonne che EMCore vuole.
    public func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID {
        try await translate {
            try await checkout.recordPayment(
                orderId: payment.orderID,
                method: payment.method,
                amountCents: payment.amount.cents,
                posReference: payment.posReference,
                fiscalDocument: payment.fiscalDocument,
                staffId: payment.staffID,
                customerId: payment.customerID
            )
        }
    }

    public func stampFiscalDocument(
        orderId: UUID,
        document: String
    ) async throws(CheckoutDataFailure) {
        try await translate {
            try await checkout.stampFiscalDocument(orderId: orderId, document: document)
        }
    }

    public func suspendOrder(
        orderId: UUID,
        customerId: UUID
    ) async throws(CheckoutDataFailure) {
        try await translate {
            try await checkout.suspendOrder(orderId: orderId, customerId: customerId)
        }
    }

    /// Traduce il documento della cassa nelle colonne che EMCore vuole.
    public func recordFiscalDocument(
        _ document: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID {
        try await translate {
            try await checkout.recordFiscalDocument(
                kind: document.kind,
                orderId: document.orderID,
                parentDocumentId: document.parentDocumentID,
                docNumber: document.docNumber,
                totalCents: document.total.cents,
                transmissionStatus: document.transmission.status,
                transmissionDetail: document.transmission.detail,
                rawResponse: document.transmission.rawResponse,
                staffId: document.staffID
            )
        }
    }

    public func fiscalDocuments(
        orderId: UUID
    ) async throws(CheckoutDataFailure) -> [FiscalDocument] {
        try await translate { try await checkout.fiscalDocuments(orderId: orderId) }
    }

    public func applyDiscount(
        orderId: UUID,
        discountCents: Int,
        staffId: UUID?,
        reason: String?
    ) async throws(CheckoutDataFailure) {
        try await translate {
            try await checkout.applyDiscount(
                orderId: orderId,
                discountCents: discountCents,
                staffId: staffId,
                reason: reason
            )
        }
    }

    public func recordTip(
        orderId: UUID,
        amountCents: Int,
        staffId: UUID?
    ) async throws(CheckoutDataFailure) {
        try await translate {
            try await checkout.recordTip(
                orderId: orderId,
                amountCents: amountCents,
                staffId: staffId
            )
        }
    }
}

public struct EMCoreCheckoutLoyaltyData: CheckoutLoyaltyDataStore {
    private let loyalty: Loyalty

    public init(loyalty: Loyalty) { self.loyalty = loyalty }

    public func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints? {
        try await translate { try await loyalty.byCard(code) }
    }

    public func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints? {
        try await translate { try await loyalty.byId(id) }
    }

    public func settings() async throws(CheckoutDataFailure) -> LoyaltySettings {
        try await translate { try await loyalty.settings() }
    }

    public func redeemAsPayment(
        customerId: UUID,
        orderId: UUID,
        points: Int,
        staffId: UUID?
    ) async throws(CheckoutDataFailure) -> Int {
        try await translate {
            try await loyalty.redeemAsPayment(
                customerId: customerId,
                orderId: orderId,
                points: points,
                staffId: staffId
            )
        }
    }
}

private func translate<Value: Sendable>(
    _ operation: () async throws -> Value
) async throws(CheckoutDataFailure) -> Value {
    do {
        return try await operation()
    } catch let error as EMCoreError {
        throw CheckoutDataFailure(error)
    } catch {
        throw .backend(String(describing: error))
    }
}

/// Le tre superfici di persistenza che la cassa pretende insieme.
///
/// Viaggiano in trio perché un conto senza i suoi incassi non è un conto: la
/// regola è della cassa, non dell'host, e stava scritta nell'app — dove un
/// secondo host avrebbe dovuto riscoprirla.
public struct CheckoutStores: Sendable {
    public let bills: any CheckoutOrderDataStore
    public let payments: any CheckoutCashierAdjustmentDataStore
    public let loyalty: any CheckoutLoyaltyDataStore

    public init(
        bills: any CheckoutOrderDataStore,
        payments: any CheckoutCashierAdjustmentDataStore,
        loyalty: any CheckoutLoyaltyDataStore
    ) {
        self.bills = bills
        self.payments = payments
        self.loyalty = loyalty
    }

    /// Le tre superfici sopra i moduli di dominio di EMCore.
    public static func emCore(
        orders: Orders,
        ledger: CheckoutLedger,
        loyalty: Loyalty
    ) -> CheckoutStores {
        CheckoutStores(
            bills: EMCoreCheckoutOrderData(orders: orders),
            payments: EMCoreCheckoutPaymentData(checkout: ledger),
            loyalty: EMCoreCheckoutLoyaltyData(loyalty: loyalty)
        )
    }

    /// Costruisce il modello di cassa per un conto.
    ///
    /// È qui perché il costruttore a otto argomenti è un dettaglio della cassa:
    /// ogni schermata che incassa lo ripeteva identico.
    @MainActor
    public func model(
        orderID: UUID,
        staffID: UUID?,
        fiscal: any FiscalDevice,
        terminal: (any PaymentDevice)?,
        configuration: CheckoutConfiguration = .standard
    ) -> CheckoutModel {
        CheckoutModel(
            orderId: orderID,
            staffId: staffID,
            orders: bills,
            checkout: payments,
            loyalty: loyalty,
            fiscal: fiscal,
            terminal: terminal,
            configuration: configuration
        )
    }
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

// Uno store che sa fare **entrambe** le cose deve dichiararlo per esteso:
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

    /// Lo store degli annulli, se lo dichiara.
    var resolvedReversals: (any CheckoutPaymentReversalDataStore)? {
        guard storeCapabilities.contains(.paymentReversal) else { return nil }
        return self as? any CheckoutPaymentReversalDataStore
    }
}
