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
}
