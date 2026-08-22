public import Foundation
public import EMCore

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

public protocol CheckoutOrderDataStore: Sendable {
    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData
}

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

public protocol CheckoutPaymentReversalDataStore: CheckoutPaymentDataStore {
    func voidPayment(id: UUID, orderId: UUID, staffId: UUID?) async throws(CheckoutDataFailure)
}

public protocol CheckoutCashierAdjustmentDataStore: CheckoutPaymentDataStore {
    func applyDiscount(
        orderId: UUID,
        discountCents: Int,
        staffId: UUID?,
        reason: String?
    ) async throws(CheckoutDataFailure)
    func recordTip(
        orderId: UUID,
        amountCents: Int,
        staffId: UUID?
    ) async throws(CheckoutDataFailure)
}

public protocol CheckoutLoyaltyDataStore: Sendable {
    func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints?
    func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints?
    func settings() async throws(CheckoutDataFailure) -> LoyaltySettings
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
