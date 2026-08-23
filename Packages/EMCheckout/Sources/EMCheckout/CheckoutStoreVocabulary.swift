public import EMDesignSystem
public import Foundation
public import EMCoreDomain
public import EMFiscalIT
public import EMMoney

/// Il vocabolario con cui la cassa parla alla propria persistenza:
/// cosa chiede, cosa consegna, e come dice che non è andata.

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
public enum CheckoutDataFailure: FallimentoLeggibile, Sendable, Equatable {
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

    /// L'esito, nel vocabolario condiviso: le parole stanno in EMDesignSystem,
    /// il tipo resta di questo pacchetto.
    public var esito: EsitoDiPersistenza {
        switch self {
        case .cancelled: .annullata
        case .mutationMayHaveCommitted: .esitoIncerto
        case .connectivity: .serverNonRaggiungibile
        case .unauthenticated: .sessioneScaduta
        case .forbidden: .rifiutata("forbidden")
        case .rejected(let codice): .rifiutata(codice)
        case .invalidResponse: .rispostaNonValida
        case .backend: .nonRiuscita
        }
    }

    public var displayMessage: String { esito.displayMessage }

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
    public init(_ outcome: FiscalOutcome) {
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
    public let method: PaymentMethodDB
    public let amount: Money
    /// Il riferimento della transazione POS, quando elettronico.
    public let posReference: String?
    /// Il documento fiscale a cui l'incasso è già legato, se c'è.
    public let fiscalDocument: String?
    public let staffID: UUID?
    public let customerID: UUID?

    public init(
        orderID: UUID,
        method: PaymentMethodDB,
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

    public init(
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID? = nil,
        docNumber: String?,
        total: Money,
        transmission: CheckoutTransmissionOutcome,
        staffID: UUID? = nil
    ) {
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
