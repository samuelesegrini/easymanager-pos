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
        struct Params: Encodable {
            let p_order_id: UUID; let p_method: String; let p_amount_cents: Int
            let p_pos_reference: String?; let p_fiscal_document: String?
            let p_staff_id: UUID?; let p_customer_id: UUID?

            // encode (non encodeIfPresent) così i nil viaggiano come `null` e la RPC
            // riceve sempre tutti i 7 parametri: PostgREST risolve l'overload per arità.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_order_id, forKey: .p_order_id)
                try c.encode(p_method, forKey: .p_method)
                try c.encode(p_amount_cents, forKey: .p_amount_cents)
                try c.encode(p_pos_reference, forKey: .p_pos_reference)
                try c.encode(p_fiscal_document, forKey: .p_fiscal_document)
                try c.encode(p_staff_id, forKey: .p_staff_id)
                try c.encode(p_customer_id, forKey: .p_customer_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_order_id, p_method, p_amount_cents, p_pos_reference
                case p_fiscal_document, p_staff_id, p_customer_id
            }
        }
        return try await client.rpc("record_payment", params: Params(
            p_order_id: orderId, p_method: method.rawValue, p_amount_cents: amountCents,
            p_pos_reference: posReference, p_fiscal_document: fiscalDocument,
            p_staff_id: staffId, p_customer_id: customerId)).execute().value
    }

    /// Timbra il numero di documento fiscale sull'ultimo pagamento dell'ordine,
    /// dopo che la RT lo ha assegnato.
    /// - Throws: Un errore di rete o dell'RPC.
    public func stampFiscalDocument(orderId: UUID, document: String) async throws {
        struct Params: Encodable { let p_order_id: UUID; let p_document: String }
        _ = try await client.rpc("stamp_fiscal_document",
            params: Params(p_order_id: orderId, p_document: document)).execute()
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
        struct Params: Encodable { let p_order_id: UUID; let p_customer_id: UUID }
        _ = try await client.rpc("suspend_order", params: Params(
            p_order_id: orderId, p_customer_id: customerId)).execute()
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
        struct Params: Encodable {
            let p_kind: String; let p_order_id: UUID?; let p_parent_document_id: UUID?
            let p_doc_number: String?; let p_total_cents: Int
            let p_transmission_status: String; let p_transmission_detail: String?
            let p_raw_response: String?; let p_staff_id: UUID?

            // encode (non encodeIfPresent) così i nil viaggiano come `null` e la
            // RPC riceve sempre tutti e 9 i parametri: PostgREST risolve
            // l'overload per arità.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_kind, forKey: .p_kind)
                try c.encode(p_order_id, forKey: .p_order_id)
                try c.encode(p_parent_document_id, forKey: .p_parent_document_id)
                try c.encode(p_doc_number, forKey: .p_doc_number)
                try c.encode(p_total_cents, forKey: .p_total_cents)
                try c.encode(p_transmission_status, forKey: .p_transmission_status)
                try c.encode(p_transmission_detail, forKey: .p_transmission_detail)
                try c.encode(p_raw_response, forKey: .p_raw_response)
                try c.encode(p_staff_id, forKey: .p_staff_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_kind, p_order_id, p_parent_document_id, p_doc_number
                case p_total_cents, p_transmission_status, p_transmission_detail
                case p_raw_response, p_staff_id
            }
        }
        return try await client.rpc("record_fiscal_document", params: Params(
            p_kind: kind.rawValue, p_order_id: orderId,
            p_parent_document_id: parentDocumentId, p_doc_number: docNumber,
            p_total_cents: totalCents, p_transmission_status: transmissionStatus.rawValue,
            p_transmission_detail: transmissionDetail, p_raw_response: rawResponse,
            p_staff_id: staffId)).execute().value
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
        struct Params: Encodable {
            let p_doc_date: String; let p_status: String
            let p_detail: String?; let p_raw: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_doc_date, forKey: .p_doc_date)
                try c.encode(p_status, forKey: .p_status)
                try c.encode(p_detail, forKey: .p_detail)
                try c.encode(p_raw, forKey: .p_raw)
            }
            enum CodingKeys: String, CodingKey { case p_doc_date, p_status, p_detail, p_raw }
        }
        return try await client.rpc("set_transmission_status", params: Params(
            p_doc_date: FiscalDocument.day(date), p_status: status.rawValue,
            p_detail: detail, p_raw: raw)).execute().value
    }
}
