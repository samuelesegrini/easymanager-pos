public import Foundation
public import EMMoney

/// Battere un documento fiscale: emetti, timbra, registra, classifica.
///
/// I quattro passi hanno un ordine che conta e un modo preciso di fallire a
/// metà: dopo la stampa non si torna indietro, quindi un timbro o una
/// registrazione caduti non annullano il documento — lo lasciano da
/// riconciliare. Vivevano dentro il modello di cassa, e il reso, che dalla cassa
/// non passa, li riscriveva a mano dentro una vista: mappava lo stato di
/// trasmissione per conto proprio, non timbrava l'ordine, e su un registro che
/// non risponde mostrava il nome di un tipo Swift mentre la RT aveva già
/// stampato.
public struct CheckoutFiscalEmitter: Sendable {
    private let issuer: any CheckoutFiscalIssuing
    private let registry: any CheckoutPaymentDataStore
    private let staffID: UUID?
    private let fiscalProfile: FiscalProfile

    public init(
        issuer: any CheckoutFiscalIssuing,
        registry: any CheckoutPaymentDataStore,
        staffID: UUID? = nil,
        fiscalProfile: FiscalProfile = .italianRestaurant
    ) {
        self.fiscalProfile = fiscalProfile
        self.issuer = issuer
        self.registry = registry
        self.staffID = staffID
    }

    /// Batte una vendita e la registra.
    public func emit(
        _ receipt: CheckoutFiscalReceipt,
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID? = nil,
        total: Money
    ) async throws(CheckoutFailure) -> FiscalEmissionResult {
        let outcome = try await print { try await issuer.issue(.sale(receipt)) }
        return await record(
            outcome, kind: kind, orderID: orderID,
            parentDocumentID: parentDocumentID, total: total,
            breakdown: checkoutVATBreakdown(of: receipt.lines, profile: fiscalProfile)
        )
    }

    /// Registra una vendita che la RT ha stampato senza che la cassa lo sapesse.
    ///
    /// La risposta si è persa e il foglio è uscito: ribatterlo conterebbe due
    /// volte lo stesso corrispettivo. Il numero lo legge una persona.
    public func recordPrinted(
        _ receipt: CheckoutFiscalReceipt,
        documentNumber: String,
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID? = nil,
        total: Money
    ) async -> FiscalEmissionResult {
        await record(
            CheckoutFiscalIssuance(documentNumber: documentNumber,
                                   transmissionDetail: "numero inserito a mano"),
            kind: kind, orderID: orderID, parentDocumentID: parentDocumentID, total: total,
            breakdown: checkoutVATBreakdown(of: receipt.lines, profile: fiscalProfile)
        )
    }

    /// Registra una vendita chiusa senza scontrino, da regolarizzare.
    /// - Returns: L'identificativo nel registro.
    public func recordEmergency(
        _ receipt: CheckoutFiscalReceipt,
        orderID: UUID,
        total: Money,
        reason: String
    ) async throws(CheckoutDataFailure) -> UUID {
        try await registry.recordFiscalDocument(CheckoutFiscalRecord(
            kind: .emergenza,
            orderID: orderID,
            docNumber: nil,
            total: total,
            transmission: CheckoutTransmissionOutcome(status: .sconosciuto, detail: reason),
            staffID: staffID,
            vatBreakdown: checkoutVATBreakdown(of: receipt.lines, profile: fiscalProfile)
        ))
    }

    /// Batte un reso e lo registra, richiamando il documento rettificato.
    ///
    /// L'ordine è quello della vendita e per la stessa ragione: prima la
    /// stampa, poi il registro. Invertirli riempirebbe il registro di resi mai
    /// usciti dalla stampante.
    public func refund(
        _ refund: CheckoutFiscalRefund,
        orderID: UUID?,
        parentDocumentID: UUID?,
        method: CheckoutPaymentMethod = .contanti
    ) async throws(CheckoutFailure) -> FiscalEmissionResult {
        let outcome = try await print { try await issuer.issue(.refund(refund)) }
        return await record(refund, outcome, orderID: orderID,
                            parentDocumentID: parentDocumentID, method: method)
    }

    /// Registra un reso che la RT ha stampato senza che la cassa lo sapesse.
    ///
    /// Come per la vendita: il numero lo legge una persona, e ribatterlo
    /// restituirebbe due volte gli stessi soldi davanti al fisco.
    public func recordPrintedRefund(
        _ refund: CheckoutFiscalRefund,
        documentNumber: String,
        orderID: UUID?,
        parentDocumentID: UUID?,
        method: CheckoutPaymentMethod = .contanti
    ) async -> FiscalEmissionResult {
        await record(
            refund,
            CheckoutFiscalIssuance(documentNumber: documentNumber,
                                   transmissionDetail: "numero inserito a mano"),
            orderID: orderID, parentDocumentID: parentDocumentID, method: method
        )
    }

    private func record(
        _ refund: CheckoutFiscalRefund,
        _ outcome: CheckoutFiscalIssuance,
        orderID: UUID?,
        parentDocumentID: UUID?,
        method: CheckoutPaymentMethod
    ) async -> FiscalEmissionResult {
        await record(
            outcome, kind: .reso, orderID: orderID,
            parentDocumentID: parentDocumentID, total: refund.total,
            breakdown: checkoutVATBreakdown(of: refund.lines, profile: fiscalProfile),
            refundMethod: method,
            refundedItems: refund.items.isEmpty ? nil : refund.items
        )
    }

    /// La stampa: l'unico passo che, fallendo, annulla l'operazione.
    private func print(
        _ operation: () async throws -> CheckoutFiscalIssuance
    ) async throws(CheckoutFailure) -> CheckoutFiscalIssuance {
        do {
            return try await operation()
        } catch let error as CheckoutFiscalNotPrinted {
            throw .hardware(error.message)
        } catch {
            // Tutto il resto è un silenzio, e un silenzio non dice che la carta
            // non sia uscita: chi sta alla cassa deve guardare la RT.
            throw .fiscalOutcomeUnknown
        }
    }

    /// Timbro e registro: quello che segue la stampa e non la può disfare.
    ///
    /// Non lancia. Un timbro o una registrazione caduti lasciano un esito da
    /// riconciliare — che è il fatto vero — invece di un errore che farebbe
    /// credere al cassiere che il documento non sia uscito.
    private func record(
        _ outcome: CheckoutFiscalIssuance,
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID?,
        total: Money,
        breakdown: [CheckoutVATAmount],
        refundMethod: CheckoutPaymentMethod? = nil,
        refundedItems: [CheckoutRefundedItem]? = nil
    ) async -> FiscalEmissionResult {
        var emission = FiscalEmissionResult(
            kind: kind,
            orderId: orderID,
            parentDocumentId: parentDocumentID,
            documentNumber: outcome.documentNumber,
            total: total,
            transmissionStatus: CheckoutTransmissionOutcome(outcome).status,
            transmissionDetail: outcome.transmissionDetail,
            rawResponse: outcome.rawResponse
        )

        var failures: [String] = []

        if let orderID {
            do {
                try await registry.stampFiscalDocument(
                    orderId: orderID, document: outcome.documentNumber
                )
                emission.stampedOrder = true
            } catch {
                failures.append(error.diagnosticDetail ?? "stamp")
            }
        } else {
            // Un reso su un documento senza ordine non ha niente da timbrare.
            emission.stampedOrder = true
        }

        // Si registra **comunque**, anche se il timbro è caduto: sono due
        // scritture indipendenti, e il registro è quella che fa esistere il
        // documento. Fermarsi al primo errore lasciava un documento stampato
        // fuori dal registro fiscale — che è il buco peggiore dei due.
        do {
            emission.recordedDocumentId = try await registry.recordFiscalDocument(
                CheckoutFiscalRecord(
                    kind: kind,
                    orderID: orderID,
                    parentDocumentID: parentDocumentID,
                    docNumber: outcome.documentNumber,
                    total: total,
                    transmission: CheckoutTransmissionOutcome(
                        status: emission.transmissionStatus,
                        detail: outcome.transmissionDetail,
                        rawResponse: outcome.rawResponse
                    ),
                    staffID: staffID,
                    vatBreakdown: breakdown,
                    refundMethod: refundMethod,
                    refundedItems: refundedItems
                )
            )
        } catch {
            failures.append(error.diagnosticDetail ?? "record")
        }
        if !failures.isEmpty {
            emission.registryFailureMessage = failures.joined(separator: "; ")
        }
        return emission
    }
}
