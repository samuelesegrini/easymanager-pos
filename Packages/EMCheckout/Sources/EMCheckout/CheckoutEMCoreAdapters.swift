public import Foundation
public import EMCoreDomain

/// Gli adapter che soddisfano la seam della cassa sopra i moduli di dominio
/// di EMCore. Traducono in entrambe le direzioni: il vocabolario della cassa
/// verso le colonne, e i fallimenti di EMCore verso quelli della cassa.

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
