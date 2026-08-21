import Foundation
import Supabase

/// L'accesso agli incassi: legge i pagamenti di un ordine e ne registra di nuovi.
///
/// La registrazione passa dall'RPC `record_payment`, che chiude l'ordine (libera
/// il tavolo) quando la somma dei pagamenti raggiunge il totale: la verità del
/// "è pagato?" vive nel database, non nel client.
public struct CheckoutRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    /// I pagamenti registrati su un ordine, dal più vecchio.
    /// - Parameter orderId: L'ordine di cui leggere gli incassi.
    /// - Returns: I ``Payment`` dell'ordine, ordinati per creazione.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func payments(orderId: UUID) async throws -> [Payment] {
        try await client.from("payments").select()
            .eq("order_id", value: orderId)
            .order("created_at").execute().value
    }

    /// Registra un pagamento; ritorna l'id creato. L'ordine si chiude da sé quando
    /// la somma dei pagamenti copre il totale.
    /// - Throws: Un errore di rete o dell'RPC (ordine non aperto, ruolo non autorizzato).
    @discardableResult
    public func recordPayment(orderId: UUID, method: PaymentMethodDB, amountCents: Int,
                              posReference: String?, fiscalDocument: String?,
                              staffId: UUID?, customerId: UUID?) async throws -> UUID {
        try await client.rpc("record_payment", params: RPCParams.postgres([
            "order_id": orderId,
            "method": method,
            "amount_cents": amountCents,
            "pos_reference": posReference,
            "fiscal_document": fiscalDocument,
            "staff_id": staffId,
            "customer_id": customerId,
        ])).execute().value
    }

    /// Timbra il numero di documento fiscale sull'ultimo pagamento dell'ordine,
    /// dopo che la RT lo ha assegnato.
    /// - Throws: Un errore di rete o dell'RPC.
    public func stampFiscalDocument(orderId: UUID, document: String) async throws {
        _ = try await client.rpc("stamp_fiscal_document", params: RPCParams.postgres([
            "order_id": orderId,
            "document": document,
        ])).execute()
    }

    /// Lascia il conto in sospeso in capo a un cliente: l'ordine si chiude, il
    /// tavolo si libera, il debito resta.
    ///
    /// Il documento fiscale con l'importo **non riscosso** va battuto *prima* di
    /// chiamarla: la vendita si registra il giorno del pasto, e l'incasso di
    /// giorni dopo non è una seconda vendita.
    /// - Parameters:
    ///   - orderId: Il conto da lasciare in sospeso.
    ///   - customerId: Il cliente a cui intestarlo.
    /// - Throws: Un errore di rete o dell'RPC (`42501` da una postazione che non
    ///   incassa, `23503` se il cliente non esiste, `23514` se il conto è già
    ///   saldato o non è aperto).
    public func suspendOrder(orderId: UUID, customerId: UUID) async throws {
        _ = try await client.rpc("suspend_order", params: RPCParams.postgres([
            "order_id": orderId,
            "customer_id": customerId,
        ])).execute()
    }

    /// Registra nel registro fiscale un documento appena emesso dalla RT.
    ///
    /// Distinto da ``stampFiscalDocument(orderId:document:)``, che lega il numero
    /// all'incasso: qui si conserva **il documento** — cosa era, quanto valeva,
    /// se è stato trasmesso e la risposta grezza del dispositivo.
    /// - Returns: L'identificativo del documento creato.
    /// - Throws: Un errore di rete o dell'RPC (`42501` da una postazione che non
    ///   è cassa o admin, `23514` per un reso senza documento originale).
    @discardableResult
    public func recordFiscalDocument(
        kind: FiscalDocumentKind, orderId: UUID?, parentDocumentId: UUID?,
        docNumber: String?, totalCents: Int, transmissionStatus: TransmissionStatus,
        transmissionDetail: String?, rawResponse: String?, staffId: UUID?
    ) async throws -> UUID {
        try await client.rpc("record_fiscal_document", params: RPCParams.postgres([
            "kind": kind,
            "order_id": orderId,
            "parent_document_id": parentDocumentId,
            "doc_number": docNumber,
            "total_cents": totalCents,
            "transmission_status": transmissionStatus,
            "transmission_detail": transmissionDetail,
            "raw_response": rawResponse,
            "staff_id": staffId,
        ])).execute().value
    }

    /// I documenti emessi per un ordine, dal più recente.
    ///
    /// Serve al saldo di un sospeso, che deve richiamare gli estremi del
    /// documento con cui l'operazione era stata registrata.
    /// - Parameter orderId: L'ordine di cui cercare i documenti.
    /// - Throws: Un errore di rete o di decodifica.
    public func fiscalDocuments(orderId: UUID) async throws -> [FiscalDocument] {
        try await client.from("fiscal_documents").select()
            .eq("order_id", value: orderId)
            .order("created_at", ascending: false).execute().value
    }

    /// I documenti emessi in un intervallo di giornate fiscali, dal più recente.
    /// - Parameters:
    ///   - from: La prima giornata da includere.
    ///   - to: L'ultima giornata da includere.
    /// - Throws: Un errore di rete o di decodifica.
    public func fiscalDocuments(from: Date, to: Date) async throws -> [FiscalDocument] {
        try await client.from("fiscal_documents").select()
            .gte("doc_date", value: FiscalDocument.day(from))
            .lte("doc_date", value: FiscalDocument.day(to))
            .order("created_at", ascending: false).execute().value
    }

    /// Timbra l'esito di trasmissione su tutti i documenti di una giornata.
    ///
    /// La trasmissione dei corrispettivi è per giornata, non per scontrino: la
    /// RT dice com'è andato l'ultimo invio, e quell'esito vale per i documenti
    /// di quel giorno.
    /// - Returns: Quanti documenti sono stati timbrati.
    /// - Throws: Un errore di rete o dell'RPC.
    @discardableResult
    public func setTransmissionStatus(date: Date, status: TransmissionStatus,
                                      detail: String?, raw: String?) async throws -> Int {
        let docDate = FiscalDocument.day(date)
        return try await client.rpc("set_transmission_status",
                                    params: RPCParams.postgres([
                                        "doc_date": docDate,
                                        "status": status,
                                        "detail": detail,
                                        "raw": raw,
                                    ]))
            .execute().value
    }
}
