public import Foundation
public import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
public import EMMoney

/// L'esito osservabile dell'emissione di un documento fiscale.
public struct FiscalEmissionResult: Sendable, Equatable {
    /// Il tipo di documento fiscale emesso o tentato.
    public let kind: FiscalDocumentKind
    /// L'ordine associato all'emissione fiscale, quando presente.
    public let orderId: UUID?
    /// Il documento fiscale originale richiamato da questa emissione, quando presente.
    public let parentDocumentId: UUID?
    /// Il numero documento restituito dalla RT.
    public let documentNumber: String
    /// Il totale coperto dal documento fiscale.
    public let total: Money
    /// Stato di trasmissione registrato per l'esito RT.
    public let transmissionStatus: TransmissionStatus
    /// Dettaglio leggibile restituito dalla RT o dall'adapter fiscale.
    public let transmissionDetail: String?
    /// Risposta grezza dell'adapter fiscale conservata per diagnostica.
    public let rawResponse: String?
    /// Indica se l'ordine è stato timbrato localmente con il numero documento RT.
    public var stampedOrder: Bool
    /// Identificativo del registro fiscale locale, quando la registrazione è riuscita.
    public var recordedDocumentId: UUID?
    /// Errore del registro locale conservato dopo un'emissione RT riuscita.
    public var registryFailureMessage: String?

    public init(
        kind: FiscalDocumentKind,
        orderId: UUID?,
        parentDocumentId: UUID?,
        documentNumber: String,
        total: Money,
        transmissionStatus: TransmissionStatus,
        transmissionDetail: String?,
        rawResponse: String?,
        stampedOrder: Bool = false,
        recordedDocumentId: UUID? = nil,
        registryFailureMessage: String? = nil
    ) {
        self.kind = kind
        self.orderId = orderId
        self.parentDocumentId = parentDocumentId
        self.documentNumber = documentNumber
        self.total = total
        self.transmissionStatus = transmissionStatus
        self.transmissionDetail = transmissionDetail
        self.rawResponse = rawResponse
        self.stampedOrder = stampedOrder
        self.recordedDocumentId = recordedDocumentId
        self.registryFailureMessage = registryFailureMessage
    }

    /// `true` quando la RT ha emesso un documento, ma la persistenza locale va verificata.
    public var needsReconciliation: Bool {
        !stampedOrder || recordedDocumentId == nil
    }

}

/// Tipo di documento da registrare quando un conto viene saldato.
public func settlementFiscalDocumentKind(isSuspended: Bool) -> FiscalDocumentKind {
    isSuspended ? .saldoSospeso : .scontrino
}
