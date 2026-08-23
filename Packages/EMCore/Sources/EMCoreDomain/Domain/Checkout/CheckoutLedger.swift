public import Foundation

package protocol CheckoutLedgerBackend: Sendable {
    func payments(orderId: UUID) async throws(EMCoreError) -> [Payment]
    func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws(EMCoreError) -> UUID
    func stampFiscalDocument(orderId: UUID, document: String) async throws(EMCoreError)
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(EMCoreError)
    func applyDiscount(
        orderId: UUID,
        discountCents: Int,
        staffId: UUID?,
        reason: String?
    ) async throws(EMCoreError)
    func recordTip(orderId: UUID, amountCents: Int, staffId: UUID?) async throws(EMCoreError)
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
    ) async throws(EMCoreError) -> UUID
    func fiscalDocuments(orderId: UUID) async throws(EMCoreError) -> [FiscalDocument]
    func fiscalDocuments(from: Date, to: Date) async throws(EMCoreError) -> [FiscalDocument]
    func setTransmissionStatus(
        date: Date,
        status: TransmissionStatus,
        detail: String?,
        raw: String?
    ) async throws(EMCoreError) -> Int
}

/// Payments and fiscal records without exposing their persistence adapter.
public struct CheckoutLedger: Sendable {
    private let backend: any CheckoutLedgerBackend

    package init(backend: any CheckoutLedgerBackend) {
        self.backend = backend
    }

    public func payments(orderId: UUID) async throws(EMCoreError) -> [Payment] {
        try await backend.payments(orderId: orderId)
    }

    @discardableResult
    public func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws(EMCoreError) -> UUID {
        try await backend.recordPayment(
            orderId: orderId,
            method: method,
            amountCents: amountCents,
            posReference: posReference,
            fiscalDocument: fiscalDocument,
            staffId: staffId,
            customerId: customerId
        )
    }

    public func stampFiscalDocument(
        orderId: UUID,
        document: String
    ) async throws(EMCoreError) {
        try await backend.stampFiscalDocument(orderId: orderId, document: document)
    }

    public func suspendOrder(
        orderId: UUID,
        customerId: UUID
    ) async throws(EMCoreError) {
        try await backend.suspendOrder(orderId: orderId, customerId: customerId)
    }

    public func applyDiscount(
        orderId: UUID,
        discountCents: Int,
        staffId: UUID?,
        reason: String?
    ) async throws(EMCoreError) {
        try await backend.applyDiscount(
            orderId: orderId,
            discountCents: discountCents,
            staffId: staffId,
            reason: reason
        )
    }

    public func recordTip(
        orderId: UUID,
        amountCents: Int,
        staffId: UUID?
    ) async throws(EMCoreError) {
        try await backend.recordTip(
            orderId: orderId,
            amountCents: amountCents,
            staffId: staffId
        )
    }

    @discardableResult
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
    ) async throws(EMCoreError) -> UUID {
        try await backend.recordFiscalDocument(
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

    public func fiscalDocuments(orderId: UUID) async throws(EMCoreError) -> [FiscalDocument] {
        try await backend.fiscalDocuments(orderId: orderId)
    }

    public func fiscalDocuments(from: Date, to: Date) async throws(EMCoreError) -> [FiscalDocument] {
        try await backend.fiscalDocuments(from: from, to: to)
    }

    @discardableResult
    public func setTransmissionStatus(
        date: Date,
        status: TransmissionStatus,
        detail: String?,
        raw: String?
    ) async throws(EMCoreError) -> Int {
        try await backend.setTransmissionStatus(
            date: date,
            status: status,
            detail: detail,
            raw: raw
        )
    }
}
