public import Foundation
public import EMCheckout
public import EMLoyalty
public import EMOrderTaking
internal import EMMoney

/// Una cassa che tiene tutto in memoria.
///
/// È l'adapter deterministico del pacchetto, spedito invece che nascosto dietro
/// un trait: chi integra EMCheckout può provare il proprio flusso senza un
/// database, e le preview mostrano la schermata vera invece di una
/// dimostrazione che le somiglia.
///
/// Registra ciò che riceve — incassi, sconti, mance, documenti — così un test
/// può chiedere non solo com'è finita, ma cosa è stato scritto.
public actor InMemoryCheckoutStore {
    public private(set) var order: Order
    public private(set) var lines: [OrderLine]
    public private(set) var payments: [Payment] = []
    public private(set) var fiscalDocuments: [FiscalDocument] = []
    /// Lo sconto di conto attualmente registrato, in centesimi.
    public private(set) var discountCents = 0
    /// La mancia registrata accanto al conto, in centesimi.
    public private(set) var tipCents = 0
    /// Il cliente a cui il conto è stato intestato lasciandolo in sospeso.
    public private(set) var suspendedCustomerID: UUID?

    /// Il pagamento con carta ancora da verificare, se c'è.
    public private(set) var terminalAttempt: CheckoutTerminalAttempt?

    private var customers: [UUID: CustomerPoints]
    private var cards: [String: UUID]
    private let settingsValue: LoyaltySettings

    public init(
        order: Order,
        lines: [OrderLine],
        payments: [Payment] = [],
        customers: [CustomerPoints] = [],
        cards: [String: UUID] = [:],
        settings: LoyaltySettings = .standard
    ) {
        self.order = order
        self.lines = lines
        self.payments = payments
        self.customers = Dictionary(uniqueKeysWithValues: customers.map { ($0.id, $0) })
        self.cards = cards
        self.settingsValue = settings
    }

    /// La stessa cassa costruita da una fixture di preview.
    public init(fixture: CheckoutPreviewFixture, orderID: UUID = UUID()) {
        self.init(
            order: Order(
                id: orderID,
                tableId: nil,
                channel: .sala,
                covers: fixture.bill.covers,
                coverChargeCents: fixture.bill.coverChargeCents,
                status: .aperto,
                openedAt: Date(timeIntervalSince1970: 0),
                discountCents: fixture.bill.discountCents
            ),
            lines: fixture.bill.lines.map { item in
                OrderLine(
                    id: item.id,
                    orderId: orderID,
                    menuItemId: item.id,
                    itemName: item.name,
                    unitPriceCents: item.unitPrice.cents,
                    department: "cucina",
                    vatRate: item.vatRate,
                    quantity: item.quantity,
                    variants: [],
                    note: nil,
                    course: 1,
                    status: .inviata,
                    createdAt: Date(timeIntervalSince1970: 1)
                )
            },
            payments: fixture.payments
        )
    }

    private var currentOrder: Order {
        Order(
            id: order.id,
            tableId: order.tableId,
            channel: order.channel,
            covers: order.covers,
            coverChargeCents: order.coverChargeCents,
            waiterId: order.waiterId,
            priceListId: order.priceListId,
            status: suspendedCustomerID == nil ? order.status : .chiuso,
            settledCustomerId: suspendedCustomerID,
            openedAt: order.openedAt,
            closedAt: order.closedAt,
            discountCents: discountCents,
            tipCents: tipCents
        )
    }
}

extension InMemoryCheckoutStore: CheckoutOrderDataStore {
    public func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        CheckoutBillData(order: currentOrder, lines: lines)
    }
}

extension InMemoryCheckoutStore: CheckoutCashierAdjustmentDataStore {
    /// Sa fare tutto: è il doppio con cui si prova ogni strada.
    public nonisolated var storeCapabilities: CheckoutStoreCapabilities {
        [.paymentReversal, .cashierAdjustments, .terminalAttempts]
    }

    public func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] {
        payments
    }

    public func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID {
        let id = UUID()
        payments.append(Payment(
            id: id,
            orderId: payment.orderID,
            method: payment.method,
            amountCents: payment.amount.cents,
            posReference: payment.posReference,
            fiscalDocument: payment.fiscalDocument,
            customerId: payment.customerID,
            staffId: payment.staffID,
            createdAt: Date(timeIntervalSince1970: 1)
        ))
        return id
    }

    public func stampFiscalDocument(
        orderId: UUID, document: String
    ) async throws(CheckoutDataFailure) {}

    public func suspendOrder(
        orderId: UUID, customerId: UUID
    ) async throws(CheckoutDataFailure) {
        suspendedCustomerID = customerId
    }

    public func recordFiscalDocument(
        _ record: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID {
        let id = UUID()
        fiscalDocuments.append(FiscalDocument(
            id: id,
            kind: record.kind,
            orderId: record.orderID,
            parentDocumentId: record.parentDocumentID,
            docNumber: record.docNumber,
            docDate: Date(timeIntervalSince1970: 0),
            totalCents: record.total.cents,
            transmissionStatus: record.transmission.status,
            transmissionDetail: record.transmission.detail,
            createdAt: Date(timeIntervalSince1970: 0)
        ))
        return id
    }

    public func fiscalDocuments(
        orderId: UUID
    ) async throws(CheckoutDataFailure) -> [FiscalDocument] {
        fiscalDocuments
    }

    public func voidPayment(
        id: UUID, orderId: UUID, staffId: UUID?
    ) async throws(CheckoutDataFailure) {
        payments.removeAll { $0.id == id }
    }

    public func applyDiscount(
        orderId: UUID, discountCents: Int, staffId: UUID?, reason: String?
    ) async throws(CheckoutDataFailure) {
        self.discountCents = discountCents
    }

    public func recordTip(
        orderId: UUID, amountCents: Int, staffId: UUID?
    ) async throws(CheckoutDataFailure) {
        tipCents += amountCents
    }
}

extension InMemoryCheckoutStore: CheckoutPaymentReversalDataStore {}

extension InMemoryCheckoutStore: CheckoutTerminalAttemptDataStore {
    public func openTerminalAttempt(
        orderId: UUID
    ) async throws(CheckoutDataFailure) -> CheckoutTerminalAttempt? {
        terminalAttempt
    }

    public func beginTerminalAttempt(
        _ attempt: CheckoutTerminalAttempt, staffId: UUID?
    ) async throws(CheckoutDataFailure) {
        guard terminalAttempt == nil else { throw .paymentTerminalBusy }
        terminalAttempt = attempt
    }

    public func closeTerminalAttempt(
        id: UUID,
        resolution: CheckoutTerminalResolution,
        staffId: UUID?,
        customerId: UUID?
    ) async throws(CheckoutDataFailure) {
        guard let attempt = terminalAttempt, attempt.id == id else { return }
        switch resolution {
        case .approved(let reference):
            _ = try await recordPayment(CheckoutPaymentIntake(
                orderID: attempt.orderID, method: .pos, amount: attempt.amount,
                posReference: reference, staffID: staffId, customerID: customerId
            ))
            terminalAttempt = nil
        case .declined, .cancelled, .notSent, .notPaid:
            terminalAttempt = nil
        case .uncertain(let reference, let reason):
            terminalAttempt = CheckoutTerminalAttempt(
                id: attempt.id, orderID: attempt.orderID, amount: attempt.amount,
                terminalID: attempt.terminalID, startedAt: attempt.startedAt,
                reference: reference ?? attempt.reference, detail: reason
            )
        }
    }
}

extension InMemoryCheckoutStore: CheckoutLoyaltyDataStore {
    public func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints? {
        cards[code].flatMap { customers[$0] }
    }

    public func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints? {
        customers[id]
    }

    public func settings() async throws(CheckoutDataFailure) -> LoyaltySettings {
        settingsValue
    }

    /// I due passi vivono o muoiono insieme, come nella transazione vera.
    public func redeemAsPayment(
        customerId: UUID, orderId: UUID, points: Int, staffId: UUID?
    ) async throws(CheckoutDataFailure) -> Int {
        guard let customer = customers[customerId] else {
            throw .rejected("customer-not-found")
        }
        guard points <= customer.punti else { throw .rejected("insufficient-points") }
        let cents = points * settingsValue.pointValueCents
        customers[customerId] = CustomerPoints(
            customerId: customer.customerId,
            name: customer.name,
            cardCode: customer.cardCode,
            contact: customer.contact,
            punti: customer.punti - points
        )
        _ = try await recordPayment(CheckoutPaymentIntake(
            orderID: orderId,
            method: .altro,
            amount: Money(cents: cents),
            staffID: staffId,
            customerID: customerId
        ))
        return cents
    }
}
