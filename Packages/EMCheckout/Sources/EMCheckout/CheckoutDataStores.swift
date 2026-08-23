public import Foundation
public import EMCore
public import EMHardwareKit
public import EMFiscalIT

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

/// Registra incassi, documenti fiscali e stato dell'ordine.
public protocol CheckoutPaymentDataStore: Sendable {
    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment]
    func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws(CheckoutDataFailure) -> UUID
    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure)
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure)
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

    public func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws(CheckoutDataFailure) -> UUID {
        try await translate {
            try await checkout.recordPayment(
                orderId: orderId,
                method: method,
                amountCents: amountCents,
                posReference: posReference,
                fiscalDocument: fiscalDocument,
                staffId: staffId,
                customerId: customerId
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

    public func recordFiscalDocument(
        kind: FiscalDocumentKind,
        orderId: UUID?,
        parentDocumentId: UUID?,
        docNumber: String?,
        totalCents: Int,
        transmissionStatus: TransmissionStatus,
        transmissionDetail: String?,
        rawResponse: String?,
        staffId: UUID?
    ) async throws(CheckoutDataFailure) -> UUID {
        try await translate {
            try await checkout.recordFiscalDocument(
                kind: kind,
                orderId: orderId,
                parentDocumentId: parentDocumentId,
                docNumber: docNumber,
                totalCents: totalCents,
                transmissionStatus: transmissionStatus,
                transmissionDetail: transmissionDetail,
                rawResponse: rawResponse,
                staffId: staffId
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
