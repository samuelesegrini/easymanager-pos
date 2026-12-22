public import Foundation

/// Il tipo di un documento emesso dal registratore telematico.
///
/// Non c'è `fattura`: il locale emette scontrini e resi (decisione del titolare,
/// 2026-08-03). Aggiungerla richiede un nuovo flusso e un adapter capace di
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
    /// Una vendita chiusa senza scontrino perché la RT non funzionava.
    ///
    /// Non ha un numero e non è un documento commerciale: è il promemoria di un
    /// corrispettivo ancora da trasmettere con la procedura di emergenza.
    case emergenza

}

/// L'esito dell'invio telematico all'Agenzia delle Entrate.
///
/// Gemello di `EMHardwareKit.CheckoutFiscalTransmission`, che è la stessa cosa vista dal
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
    /// L'`Order` da cui nasce, se c'è.
    public let orderId: UUID?
    /// Il documento rettificato, per i resi.
    public let parentDocumentId: UUID?
    /// Il numero assegnato dalla RT.
    public let docNumber: String?
    /// La giornata fiscale del documento, già risolta dall'adapter nel fuso del locale.
    public let docDate: Date
    /// Il totale in centesimi interi.
    public let totalCents: Int
    /// Com'è andato l'invio telematico.
    public let transmissionStatus: TransmissionStatus
    /// Il dettaglio dell'esito, per chi deve capire cosa è successo.
    public let transmissionDetail: String?
    public let createdAt: Date
    /// Le voci tornate indietro con un reso; `nil` se il registro non le ha.
    public let refundedItems: [CheckoutRefundedItem]?

    /// Costruisce un documento fiscale da valori espliciti.
    ///
    /// Come per `Order`: un valore di dominio si costruisce, non si
    /// decodifica da un JSON scritto a mano.
    public init(id: UUID, kind: FiscalDocumentKind, orderId: UUID?,
                parentDocumentId: UUID?, docNumber: String?, docDate: Date,
                totalCents: Int, transmissionStatus: TransmissionStatus,
                transmissionDetail: String?, createdAt: Date,
                refundedItems: [CheckoutRefundedItem]? = nil) {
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
    }

}
