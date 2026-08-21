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

/// Provides the loyalty operations used by checkout.
public protocol CheckoutLoyaltyDataStore: Sendable {
    func byCard(_ code: String) async throws -> CustomerPoints?
    func byId(_ id: UUID) async throws -> CustomerPoints?
    func settings() async throws -> LoyaltySettings
    func redeem(customerId: UUID, points: Int) async throws -> Int
}

extension OrderRepository: CheckoutOrderDataStore {}
extension CheckoutRepository: CheckoutPaymentDataStore {}
extension LoyaltyRepository: CheckoutLoyaltyDataStore {}
