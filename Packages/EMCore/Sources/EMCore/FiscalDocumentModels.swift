import Foundation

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

    /// L'etichetta da mostrare nel registro.
    public var etichetta: String {
        switch self {
        case .scontrino: String(localized: "Scontrino", bundle: .module)
        case .reso: String(localized: "Reso", bundle: .module)
        case .preconto: String(localized: "Preconto", bundle: .module)
        case .saldoSospeso: String(localized: "Saldo sospeso", bundle: .module)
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
    public let docDate: Date
    /// Il totale in centesimi interi.
    public let totalCents: Int
    /// Com'è andato l'invio telematico.
    public let transmissionStatus: TransmissionStatus
    /// Il dettaglio dell'esito, per chi deve capire cosa è successo.
    public let transmissionDetail: String?
    public let createdAt: Date

    public init(id: UUID, kind: FiscalDocumentKind, orderId: UUID?,
                parentDocumentId: UUID?, docNumber: String?, docDate: Date,
                totalCents: Int, transmissionStatus: TransmissionStatus,
                transmissionDetail: String?, createdAt: Date) {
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
    }

    enum CodingKeys: String, CodingKey {
        case id, kind
        case orderId = "order_id"
        case parentDocumentId = "parent_document_id"
        case docNumber = "doc_number"
        case docDate = "doc_date"
        case totalCents = "total_cents"
        case transmissionStatus = "transmission_status"
        case transmissionDetail = "transmission_detail"
        case createdAt = "created_at"
    }

    /// `doc_date` è un `date` di Postgres (`"2026-08-05"`), non un timestamp: il
    /// decoder di data configurato per gli ISO8601 completi lo rifiuterebbe.
    /// Si legge a mano, nel fuso del locale — è una giornata fiscale, e la
    /// giornata fiscale è quella di Roma, non di UTC.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(FiscalDocumentKind.self, forKey: .kind)
        orderId = try c.decodeIfPresent(UUID.self, forKey: .orderId)
        parentDocumentId = try c.decodeIfPresent(UUID.self, forKey: .parentDocumentId)
        docNumber = try c.decodeIfPresent(String.self, forKey: .docNumber)
        totalCents = try c.decode(Int.self, forKey: .totalCents)
        transmissionStatus = try c.decode(TransmissionStatus.self, forKey: .transmissionStatus)
        transmissionDetail = try c.decodeIfPresent(String.self, forKey: .transmissionDetail)
        createdAt = try c.decode(Date.self, forKey: .createdAt)

        let giorno = try c.decode(String.self, forKey: .docDate)
        guard let data = FiscalDocument.dayFormatter.date(from: giorno) else {
            throw DecodingError.dataCorruptedError(
                forKey: .docDate, in: c,
                debugDescription: "giornata fiscale non leggibile: \(giorno)")
        }
        docDate = data
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(orderId, forKey: .orderId)
        try c.encodeIfPresent(parentDocumentId, forKey: .parentDocumentId)
        try c.encodeIfPresent(docNumber, forKey: .docNumber)
        try c.encode(FiscalDocument.dayFormatter.string(from: docDate), forKey: .docDate)
        try c.encode(totalCents, forKey: .totalCents)
        try c.encode(transmissionStatus, forKey: .transmissionStatus)
        try c.encodeIfPresent(transmissionDetail, forKey: .transmissionDetail)
        try c.encode(createdAt, forKey: .createdAt)
    }

    /// Il formato `date` di Postgres, nel fuso del locale.
    ///
    /// `en_US_POSIX` e calendario gregoriano espliciti: con la lingua di sistema
    /// un calendario non gregoriano scriverebbe un anno diverso, e la query per
    /// giornata non troverebbe più niente.
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// La giornata fiscale di una data, nella forma che il database si aspetta.
    public static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
}
