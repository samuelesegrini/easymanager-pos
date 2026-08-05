import Foundation
import Supabase

/// L'accesso ai clienti loyalty: ricerca per tessera, saldo, riscatto.
///
/// I punti maturano da soli a ogni incasso con un cliente agganciato (trigger sul
/// database): qui non c'è un metodo per accreditarli, e non deve esserci — se
/// l'accredito dipendesse da una chiamata dell'app, un incasso da un'altra strada
/// non darebbe punti.
public struct LoyaltyRepository: Sendable {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) { self.client = client }

    /// Tutti i clienti col saldo, in ordine di nome.
    public func customers() async throws -> [CustomerPoints] {
        try await client.from("customer_points").select().order("name").execute().value
    }

    /// Il cliente con questo codice tessera, se esiste.
    /// - Parameter code: Il codice letto dalla fotocamera o digitato.
    /// - Returns: Il ``CustomerPoints``, o `nil` se la tessera non è censita.
    public func byCard(_ code: String) async throws -> CustomerPoints? {
        let rows: [CustomerPoints] = try await client.from("customer_points").select()
            .eq("card_code", value: code).limit(1).execute().value
        return rows.first
    }

    /// Il cliente per identificativo, per ricaricare il saldo dopo un movimento.
    public func byId(_ id: UUID) async throws -> CustomerPoints? {
        let rows: [CustomerPoints] = try await client.from("customer_points").select()
            .eq("customer_id", value: id).limit(1).execute().value
        return rows.first
    }

    /// Le regole punti configurate.
    public func settings() async throws -> LoyaltySettings {
        let rows: [LoyaltySettings] = try await client.from("loyalty_settings")
            .select("cents_per_point,point_value_cents").limit(1).execute().value
        return rows.first ?? .standard
    }

    /// Crea un cliente (tessera opzionale).
    /// - Returns: L'identificativo del nuovo cliente.
    /// - Throws: Un errore di rete, o il conflitto se la tessera è già assegnata.
    @discardableResult
    public func createCustomer(name: String, contact: String?, cardCode: String?) async throws -> UUID {
        struct Row: Encodable {
            let name: String
            let contact: String?
            let card_code: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(name, forKey: .name)
                try c.encode(contact, forKey: .contact)
                try c.encode(card_code, forKey: .card_code)
            }
            enum CodingKeys: String, CodingKey { case name, contact, card_code }
        }
        struct Created: Decodable { let id: UUID }
        let created: Created = try await client.from("customers")
            .insert(Row(name: name, contact: contact, card_code: cardCode))
            .select("id").single().execute().value
        return created.id
    }

    /// Riscatta punti; ritorna lo sconto maturato **in centesimi**.
    ///
    /// Se i punti non bastano il database rifiuta: non si sconta a vuoto.
    /// - Throws: L'errore dell'RPC (saldo insufficiente, ruolo non abilitato).
    public func redeem(customerId: UUID, points: Int) async throws -> Int {
        struct Params: Encodable { let p_customer_id: UUID; let p_points: Int }
        return try await client.rpc("redeem_points",
            params: Params(p_customer_id: customerId, p_points: points)).execute().value
    }

    /// I clienti che hanno conti da saldare, dal debito più alto.
    ///
    /// Chi non deve niente non c'è: la vista `customer_open_balance` lo esclude,
    /// quindi un elenco vuoto vuol dire davvero «nessuno deve niente».
    /// - Throws: Un errore di rete o di decodifica.
    public func openBalances() async throws -> [CustomerOpenBalance] {
        try await client.from("customer_open_balance").select()
            .order("balance_cents", ascending: false).execute().value
    }

    /// I conti che un cliente ha lasciato in sospeso, dal più vecchio.
    /// - Parameter customerId: Il cliente di cui leggere i sospesi.
    /// - Throws: Un errore di rete o di decodifica.
    public func suspendedOrders(customerId: UUID) async throws -> [Order] {
        try await client.from("orders").select()
            .eq("settled_customer_id", value: customerId)
            .eq("status", value: "chiuso")
            .order("closed_at").execute().value
    }
}
