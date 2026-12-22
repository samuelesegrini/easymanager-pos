public import Foundation
public import EMEssentials
public import EMMoney
public import EMOrderTaking

/// Il vocabolario con cui la cassa parla alla propria persistenza:
/// cosa chiede, cosa consegna, e come dice che non è andata.

public struct CheckoutBillData: Sendable, Equatable {
    public let order: Order
    public let lines: [OrderLine]

    public init(order: Order, lines: [OrderLine]) {
        self.order = order
        self.lines = lines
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
    /// C'è già un pagamento con carta da verificare, su questo conto o su questo
    /// terminale.
    case paymentTerminalBusy
    /// L'operazione del POS ha già pagato un altro conto.
    case duplicatePaymentReference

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
        case .paymentTerminalBusy:
            "payment-terminal-busy"
        case .duplicatePaymentReference:
            "duplicate-payment-reference"
        case .rejected(let detail), .invalidResponse(let detail), .backend(let detail):
            detail
        }
    }

}

/// Legge il conto da incassare in una lettura sola.
///
/// Righe e ordine arrivano insieme perché il dovuto è righe **più**
/// `covers × cover_charge_cents`: un'implementazione che le legge in due
/// momenti può servire un totale che non è mai esistito.

public struct CheckoutTransmissionOutcome: Sendable, Equatable {
    public let status: TransmissionStatus
    /// L'esito leggibile, per chi deve capire cosa è successo.
    public let detail: String?
    /// La risposta della RT così com'è arrivata, per la diagnostica.
    public let rawResponse: String?

    public init(status: TransmissionStatus, detail: String? = nil, rawResponse: String? = nil) {
        self.status = status
        self.detail = detail
        self.rawResponse = rawResponse
    }

    /// L'esito come lo racconta la RT.
    ///
    /// La conversione sta qui e non nei chiamanti: uno stato che la RT non sa
    /// nominare è `.sconosciuto`, e chi lo mappa per conto proprio prima o poi
    /// sceglie un default diverso.
    public init(_ outcome: CheckoutFiscalIssuance) {
        self.init(
            status: TransmissionStatus(rawValue: outcome.transmission.rawValue) ?? .sconosciuto,
            detail: outcome.transmissionDetail,
            rawResponse: outcome.rawResponse
        )
    }
}

/// Un incasso da registrare, nel vocabolario della cassa.
///
/// Erano sette parametri nell'ordine delle colonne del database: chi
/// implementava lo store leggeva la firma e imparava lo schema, non il gesto.
public struct CheckoutPaymentIntake: Sendable, Equatable {
    public let orderID: UUID
    public let method: CheckoutPaymentMethod
    public let amount: Money
    /// Il riferimento della transazione POS, quando elettronico.
    public let posReference: String?
    /// Il documento fiscale a cui l'incasso è già legato, se c'è.
    public let fiscalDocument: String?
    public let staffID: UUID?
    public let customerID: UUID?

    public init(
        orderID: UUID,
        method: CheckoutPaymentMethod,
        amount: Money,
        posReference: String? = nil,
        fiscalDocument: String? = nil,
        staffID: UUID? = nil,
        customerID: UUID? = nil
    ) {
        self.orderID = orderID
        self.method = method
        self.amount = amount
        self.posReference = posReference
        self.fiscalDocument = fiscalDocument
        self.staffID = staffID
        self.customerID = customerID
    }
}

/// Un documento fiscale da mettere nel registro.
public struct CheckoutFiscalRecord: Sendable, Equatable {
    public let kind: FiscalDocumentKind
    public let orderID: UUID?
    /// Il documento rettificato o richiamato, per resi e saldi di sospesi.
    public let parentDocumentID: UUID?
    /// Il numero che la RT ha assegnato.
    public let docNumber: String?
    public let total: Money
    public let transmission: CheckoutTransmissionOutcome
    public let staffID: UUID?
    /// Lo scomposto per aliquota, dalle righe mandate alla RT.
    public let vatBreakdown: [CheckoutVATAmount]?
    /// Come si è restituito il denaro di un reso.
    public let refundMethod: CheckoutPaymentMethod?
    /// Le voci del conto tornate indietro con un reso.
    public let refundedItems: [CheckoutRefundedItem]?

    public init(
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID? = nil,
        docNumber: String?,
        total: Money,
        transmission: CheckoutTransmissionOutcome,
        staffID: UUID? = nil,
        vatBreakdown: [CheckoutVATAmount]? = nil,
        refundMethod: CheckoutPaymentMethod? = nil,
        refundedItems: [CheckoutRefundedItem]? = nil
    ) {
        self.refundedItems = refundedItems
        self.vatBreakdown = vatBreakdown
        self.refundMethod = refundMethod
        self.kind = kind
        self.orderID = orderID
        self.parentDocumentID = parentDocumentID
        self.docNumber = docNumber
        self.total = total
        self.transmission = transmission
        self.staffID = staffID
    }
}

/// Cosa uno store di cassa sa fare, oltre a incassare.
///
/// Era una domanda che il modello poneva con un `as?` a tempo di esecuzione:
/// un adapter non aveva modo di **dichiarare** cosa supporta, e chi ne scriveva
/// uno nuovo scopriva la risposta solo vedendo un pulsante spento. Adesso è un
/// valore, e conformarsi al protocollo senza dirlo non basta più.
