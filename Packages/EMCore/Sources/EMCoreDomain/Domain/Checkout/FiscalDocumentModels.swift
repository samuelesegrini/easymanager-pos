public import Foundation

/// Il tipo di un documento emesso dal registratore telematico.
///
/// Non c'è `fattura`: il locale emette scontrini e resi (decisione del titolare,
/// 2026-08-03). Aggiungerla vuol dire allargare la `check` sul database e
/// scrivere il documento — non è un caso dimenticato.
public enum FiscalDocumentKind: String, Codable, Sendable, CaseIterable {
    /// Documento commerciale di vendita.
    case scontrino
    /// Documento di reso, che rettifica uno scontrino precedente.
    case reso
    /// Preconto: non è fiscale, ma è un documento che il locale stampa e che
    /// vale la pena ritrovare.
    case preconto
    /// Il saldo di un corrispettivo prima non riscosso: il secondo documento
    /// commerciale di un conto sospeso, che richiama il primo.
    ///
    /// È un tipo a sé e non un secondo `scontrino` perché **non è una seconda
    /// vendita**: sommare i totali dei documenti conterebbe due volte lo stesso
    /// pasto. Per le prestazioni di servizi va emesso comunque, perché il
    /// momento impositivo IVA è il pagamento (circolare AdE 3/E del 21/02/2020).
    case saldoSospeso = "saldo_sospeso"
    /// Una vendita chiusa con il registratore fermo o assente: **non** è un
    /// documento commerciale, è la traccia di quello da emettere con la
    /// procedura di emergenza. Il totale per aliquota è obbligatorio, perché
    /// serve a farlo; si chiude indicando il riferimento con cui si è regolarizzata.
    case emergenza

    /// L'etichetta da mostrare nel registro.
    public var etichetta: String {
        switch self {
        case .scontrino: String(localized: "Scontrino", bundle: .module)
        case .reso: String(localized: "Reso", bundle: .module)
        case .preconto: String(localized: "Preconto", bundle: .module)
        case .saldoSospeso: String(localized: "Saldo sospeso", bundle: .module)
        case .emergenza: String(localized: "Da regolarizzare", bundle: .module)
        }
    }
}

/// L'esito dell'invio telematico all'Agenzia delle Entrate, come sta a database.
///
/// Gemello di `EMHardwareKit.FiscalTransmission`, che è la stessa cosa vista dal
/// dispositivo. Sono due tipi perché i pacchetti non si importano fra loro
/// (spec §4): a tradurli è l'app, in una riga.
public enum TransmissionStatus: String, Codable, Sendable, CaseIterable {
    /// Il dispositivo non ha riportato un esito interpretabile.
    case sconosciuto
    /// L'ultimo invio è andato a buon fine.
    case ok
    /// L'ultimo invio è stato rifiutato o non è partito.
    case errore
}

/// Quante unità di una voce del conto sono tornate indietro con un reso.
public struct RefundedItem: Codable, Sendable, Hashable {
    /// La riga d'ordine, o l'identificativo del coperto.
    public let id: UUID
    public let quantity: Int

    public init(id: UUID, quantity: Int) {
        self.id = id
        self.quantity = quantity
    }
}

/// Un documento emesso, come sta nel registro.
public struct FiscalDocument: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    public let kind: FiscalDocumentKind
    /// L'``Order`` da cui nasce, se c'è.
    public let orderId: UUID?
    /// Il documento rettificato, per i resi.
    public let parentDocumentId: UUID?
    /// Il numero assegnato dalla RT.
    public let docNumber: String?
    /// La giornata fiscale del documento.
    ///
    /// È un `date` di Postgres (`"2026-08-05"`), letto nel fuso del locale: la
    /// giornata fiscale è quella di Roma, non di UTC.
    public private(set) var docDate: Date
    /// Il totale in centesimi interi.
    public let totalCents: Int
    /// Com'è andato l'invio telematico.
    public let transmissionStatus: TransmissionStatus
    /// Il dettaglio dell'esito, per chi deve capire cosa è successo.
    public let transmissionDetail: String?
    public let createdAt: Date
    /// Il totale scomposto per aliquota; `nil` sui documenti precedenti la 0.5.
    public let vatBreakdown: [VATAmount]?
    /// Come è stato rimborsato, per i resi.
    public let refundMethod: RefundMethod?
    /// Le voci tornate indietro con un reso; `nil` sui resi precedenti la 0.9.
    public let refundedItems: [RefundedItem]?
    /// Quando una vendita in emergenza è stata regolarizzata.
    public let regularizedAt: Date?
    /// Il documento con cui è stata regolarizzata.
    public let regularizedReference: String?

    /// Una vendita in emergenza che aspetta ancora il suo documento.
    public var needsRegularization: Bool { kind == .emergenza && regularizedAt == nil }

    /// Costruisce un documento fiscale da valori espliciti.
    ///
    /// Come per ``Order``: un valore di dominio si costruisce, non si
    /// decodifica da un JSON scritto a mano.
    public init(id: UUID, kind: FiscalDocumentKind, orderId: UUID?,
                parentDocumentId: UUID?, docNumber: String?, docDate: Date,
                totalCents: Int, transmissionStatus: TransmissionStatus,
                transmissionDetail: String?, createdAt: Date,
                vatBreakdown: [VATAmount]? = nil, refundMethod: RefundMethod? = nil,
                regularizedAt: Date? = nil, regularizedReference: String? = nil,
                refundedItems: [RefundedItem]? = nil) {
        self.refundedItems = refundedItems
        self.id = id
        self.kind = kind
        self.orderId = orderId
        self.parentDocumentId = parentDocumentId
        self.docNumber = docNumber
        self.docDate = docDate
        self.totalCents = totalCents
        self.transmissionStatus = transmissionStatus
        self.transmissionDetail = transmissionDetail
        self.createdAt = createdAt
        self.vatBreakdown = vatBreakdown
        self.refundMethod = refundMethod
        self.regularizedAt = regularizedAt
        self.regularizedReference = regularizedReference
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, orderId, parentDocumentId, docNumber, docDate, totalCents
        case transmissionStatus, transmissionDetail, createdAt
        case vatBreakdown, refundMethod, refundedItems, regularizedAt, regularizedReference
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(FiscalDocumentKind.self, forKey: .kind)
        orderId = try container.decodeIfPresent(UUID.self, forKey: .orderId)
        parentDocumentId = try container.decodeIfPresent(UUID.self, forKey: .parentDocumentId)
        docNumber = try container.decodeIfPresent(String.self, forKey: .docNumber)
        let day = try container.decode(String.self, forKey: .docDate)
        docDate = try PostgresDay<RomeDay>.date(day)
        totalCents = try container.decode(Int.self, forKey: .totalCents)
        transmissionStatus = try container.decode(TransmissionStatus.self, forKey: .transmissionStatus)
        transmissionDetail = try container.decodeIfPresent(String.self, forKey: .transmissionDetail)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        vatBreakdown = try container.decodeIfPresent([VATAmount].self, forKey: .vatBreakdown)
        refundMethod = try container.decodeIfPresent(RefundMethod.self, forKey: .refundMethod)
        refundedItems = try container.decodeIfPresent([RefundedItem].self, forKey: .refundedItems)
        regularizedAt = try container.decodeIfPresent(Date.self, forKey: .regularizedAt)
        regularizedReference = try container.decodeIfPresent(String.self, forKey: .regularizedReference)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(orderId, forKey: .orderId)
        try container.encodeIfPresent(parentDocumentId, forKey: .parentDocumentId)
        try container.encodeIfPresent(docNumber, forKey: .docNumber)
        try container.encode(PostgresDay<RomeDay>.stringa(docDate), forKey: .docDate)
        try container.encode(totalCents, forKey: .totalCents)
        try container.encode(transmissionStatus, forKey: .transmissionStatus)
        try container.encodeIfPresent(transmissionDetail, forKey: .transmissionDetail)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(vatBreakdown, forKey: .vatBreakdown)
        try container.encodeIfPresent(refundMethod, forKey: .refundMethod)
        try container.encodeIfPresent(refundedItems, forKey: .refundedItems)
        try container.encodeIfPresent(regularizedAt, forKey: .regularizedAt)
        try container.encodeIfPresent(regularizedReference, forKey: .regularizedReference)
    }


    /// La giornata fiscale di una data, nella forma che il database si aspetta.
    public static func day(_ date: Date) -> String { PostgresDay<RomeDay>.stringa(date) }
}

/// Una chiusura giornaliera della RT (`00053`): i documenti che ha portato via
/// condividono l'esito dell'invio.
public struct FiscalClosing: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Quando la RT ha chiuso.
    public let closedAt: Date
    /// Chiusa dal pannello della RT, e solo annotata dall'app.
    public let fromPanel: Bool
    public let transmissionStatus: TransmissionStatus
    public let transmissionDetail: String?
    /// Quando si è chiesto l'esito alla RT; `nil` se nessuno l'ha ancora fatto.
    public let verifiedAt: Date?

    public init(id: UUID, closedAt: Date, fromPanel: Bool = false,
                transmissionStatus: TransmissionStatus = .sconosciuto,
                transmissionDetail: String? = nil, verifiedAt: Date? = nil) {
        self.id = id
        self.closedAt = closedAt
        self.fromPanel = fromPanel
        self.transmissionStatus = transmissionStatus
        self.transmissionDetail = transmissionDetail
        self.verifiedAt = verifiedAt
    }
}
