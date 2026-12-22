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
        staffId: UUID?,
        vatBreakdown: [VATAmount]?,
        refundMethod: RefundMethod?,
        refundedItems: [RefundedItem]?
    ) async throws(EMCoreError) -> UUID
    func fiscalDocuments(orderId: UUID) async throws(EMCoreError) -> [FiscalDocument]
    func fiscalDocuments(from: Date, to: Date) async throws(EMCoreError) -> [FiscalDocument]
    func setTransmissionStatus(
        date: Date,
        status: TransmissionStatus,
        detail: String?,
        raw: String?
    ) async throws(EMCoreError) -> Int
    func openPosAttempt(orderId: UUID) async throws(EMCoreError) -> PosAttempt?
    func beginPosAttempt(
        id: UUID, orderId: UUID, amountCents: Int, terminal: String, staffId: UUID?
    ) async throws(EMCoreError)
    func closePosAttempt(
        id: UUID, status: PosAttemptStatus, reference: String?, detail: String?,
        staffId: UUID?, customerId: UUID?
    ) async throws(EMCoreError) -> UUID?
    func documentsToRegularize() async throws(EMCoreError) -> [FiscalDocument]
    func regularize(documentId: UUID, reference: String) async throws(EMCoreError)
    func unfiscalizedOrders(from: Date, to: Date) async throws(EMCoreError) -> [UnfiscalizedOrder]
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
        staffId: UUID?,
        vatBreakdown: [VATAmount]? = nil,
        refundMethod: RefundMethod? = nil,
        refundedItems: [RefundedItem]? = nil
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
            staffId: staffId,
            vatBreakdown: vatBreakdown,
            refundMethod: refundMethod,
            refundedItems: refundedItems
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

    // MARK: - Il pagamento mandato al POS

    /// Il pagamento con carta di cui non si conosce l'esito su un conto, se c'è.
    public func openPosAttempt(orderId: UUID) async throws(EMCoreError) -> PosAttempt? {
        try await backend.openPosAttempt(orderId: orderId)
    }

    /// Annota l'importo **prima** di mandarlo al terminale.
    ///
    /// Fallisce con il codice `55006` se su quel conto o su quel terminale c'è
    /// già un pagamento da verificare.
    public func beginPosAttempt(
        id: UUID, orderId: UUID, amountCents: Int, terminal: String, staffId: UUID?
    ) async throws(EMCoreError) {
        try await backend.beginPosAttempt(
            id: id, orderId: orderId, amountCents: amountCents, terminal: terminal, staffId: staffId
        )
    }

    /// Scrive com'è finito. Con `approvato` registra anche l'incasso, nella
    /// stessa transazione, e ripeterla restituisce lo stesso incasso.
    /// - Returns: L'incasso registrato; `nil` per ogni altro esito.
    @discardableResult
    public func closePosAttempt(
        id: UUID, status: PosAttemptStatus, reference: String?, detail: String?,
        staffId: UUID?, customerId: UUID?
    ) async throws(EMCoreError) -> UUID? {
        try await backend.closePosAttempt(
            id: id, status: status, reference: reference, detail: detail,
            staffId: staffId, customerId: customerId
        )
    }

    // MARK: - Il servizio con il registratore fermo

    /// Le vendite chiuse senza scontrino che aspettano ancora il documento, dalla
    /// più vecchia: tutte, senza un periodo, perché una dimenticata è proprio
    /// quella che non si andrebbe a cercare.
    public func documentsToRegularize() async throws(EMCoreError) -> [FiscalDocument] {
        try await backend.documentsToRegularize()
    }

    /// Segna che una vendita in emergenza ha avuto il suo documento.
    /// - Parameter reference: Il numero del documento emesso con la procedura di
    ///   emergenza.
    public func regularize(documentId: UUID, reference: String) async throws(EMCoreError) {
        try await backend.regularize(documentId: documentId, reference: reference)
    }

    /// I conti incassati di cui non risulta nessun documento: l'app chiusa fra
    /// l'incasso e lo scontrino, o la registrazione mai arrivata.
    public func unfiscalizedOrders(from: Date, to: Date) async throws(EMCoreError) -> [UnfiscalizedOrder] {
        try await backend.unfiscalizedOrders(from: from, to: to)
    }
}
