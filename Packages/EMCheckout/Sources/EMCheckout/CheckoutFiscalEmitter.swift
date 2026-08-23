public import Foundation
public import EMCoreDomain
public import EMFiscalIT
public import EMMoney
internal import EMHardwareKit

/// Chi sa battere un documento sulla RT.
///
/// È l'interfaccia della cassa, non quella di EMFiscalIT, perché i due
/// chiamanti la raggiungono in modi diversi e per una ragione: il conto batte
/// sul dispositivo che gli è stato dato, il reso passa dall'hub, che serializza
/// la corsia e impedisce a un reso e a uno scontrino di intrecciarsi sulla
/// stessa stampante.
public protocol CheckoutFiscalIssuer: Sendable {
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome
}

/// L'issuer che batte su un dispositivo fiscale preso direttamente.
public struct CheckoutDeviceIssuer: CheckoutFiscalIssuer {
    private let device: any FiscalDevice

    public init(device: any FiscalDevice) {
        self.device = device
    }

    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        try await device.receipt(receipt)
    }

    public func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        try await device.refund(refund)
    }
}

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
    private let issuer: any CheckoutFiscalIssuer
    private let registry: any CheckoutPaymentDataStore
    private let staffID: UUID?

    public init(
        issuer: any CheckoutFiscalIssuer,
        registry: any CheckoutPaymentDataStore,
        staffID: UUID? = nil
    ) {
        self.issuer = issuer
        self.registry = registry
        self.staffID = staffID
    }

    /// Batte una vendita e la registra.
    public func emit(
        _ receipt: FiscalReceipt,
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID? = nil,
        total: Money
    ) async throws(CheckoutFailure) -> FiscalEmissionResult {
        let outcome = try await print { try await issuer.receipt(receipt) }
        return await record(
            outcome, kind: kind, orderID: orderID,
            parentDocumentID: parentDocumentID, total: total
        )
    }

    /// Batte un reso e lo registra, richiamando il documento rettificato.
    ///
    /// L'ordine è quello della vendita e per la stessa ragione: prima la
    /// stampa, poi il registro. Invertirli riempirebbe il registro di resi mai
    /// usciti dalla stampante.
    public func refund(
        _ refund: FiscalRefund,
        orderID: UUID?,
        parentDocumentID: UUID?
    ) async throws(CheckoutFailure) -> FiscalEmissionResult {
        let outcome = try await print { try await issuer.refund(refund) }
        return await record(
            outcome, kind: .reso, orderID: orderID,
            parentDocumentID: parentDocumentID, total: refund.total
        )
    }

    /// La stampa: l'unico passo che, fallendo, annulla l'operazione.
    private func print(
        _ operation: () async throws -> FiscalOutcome
    ) async throws(CheckoutFailure) -> FiscalOutcome {
        do {
            return try await operation()
        } catch let issue as HardwareIssue {
            throw .hardware(issue.displayMessage)
        } catch {
            // `.hardware` si mostra al cassiere: qui non ci va
            // `String(describing:)`, che stamperebbe il nome di un tipo Swift
            // sullo schermo di cassa.
            throw .hardware(String(
                localized: "Il registratore telematico non ha risposto.",
                bundle: .module
            ))
        }
    }

    /// Timbro e registro: quello che segue la stampa e non la può disfare.
    ///
    /// Non lancia. Un timbro o una registrazione caduti lasciano un esito da
    /// riconciliare — che è il fatto vero — invece di un errore che farebbe
    /// credere al cassiere che il documento non sia uscito.
    private func record(
        _ outcome: FiscalOutcome,
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID?,
        total: Money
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
                    staffID: staffID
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
