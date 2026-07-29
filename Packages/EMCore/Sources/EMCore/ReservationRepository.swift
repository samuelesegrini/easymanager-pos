import Foundation
import Supabase

/// L'accesso all'agenda prenotazioni.
///
/// Le scritture passano da RPC: il vincolo anti-sovrapposizione vive nel database
/// e va incontrato lì, non aggirato con un insert diretto. Quando due postazioni
/// prenotano lo stesso tavolo nella stessa fascia, la seconda riceve un errore —
/// è la difesa, non un caso limite da nascondere.
public struct ReservationRepository: Sendable {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) { self.client = client }

    /// Le prenotazioni di un giorno (fuso del dispositivo), in ordine di orario.
    /// - Parameter date: Un istante qualunque dentro il giorno voluto.
    /// - Returns: Le ``Reservation`` che iniziano in quel giorno.
    /// - Throws: Un errore di rete o di decodifica.
    public func day(_ date: Date) async throws -> [Reservation] {
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: date)
        let to = calendar.date(byAdding: .day, value: 1, to: from) ?? from
        let iso = ISO8601DateFormatter()
        return try await client.from("reservations_day").select()
            .gte("starts_at", value: iso.string(from: from))
            .lt("starts_at", value: iso.string(from: to))
            .order("starts_at").execute().value
    }

    /// Crea (`id` nil) o aggiorna una prenotazione.
    /// - Returns: L'identificativo della prenotazione salvata.
    /// - Throws: L'errore dell'RPC; in particolare la violazione del vincolo se il
    ///   tavolo è già prenotato in una finestra che si accavalla.
    @discardableResult
    public func save(id: UUID?, customerName: String, phone: String?,
                     startsAt: Date, endsAt: Date, covers: Int, tableId: UUID?,
                     note: String?, customerId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_id: UUID?
            let p_customer_name: String
            let p_phone: String?
            let p_starts_at: String
            let p_ends_at: String
            let p_covers: Int
            let p_table_id: UUID?
            let p_note: String?
            let p_customer_id: UUID?

            // encode (non encodeIfPresent): l'encoder sintetizzato salta i nil e
            // PostgREST non troverebbe più la funzione, che risolve per arità.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_id, forKey: .p_id)
                try c.encode(p_customer_name, forKey: .p_customer_name)
                try c.encode(p_phone, forKey: .p_phone)
                try c.encode(p_starts_at, forKey: .p_starts_at)
                try c.encode(p_ends_at, forKey: .p_ends_at)
                try c.encode(p_covers, forKey: .p_covers)
                try c.encode(p_table_id, forKey: .p_table_id)
                try c.encode(p_note, forKey: .p_note)
                try c.encode(p_customer_id, forKey: .p_customer_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_id, p_customer_name, p_phone, p_starts_at, p_ends_at
                case p_covers, p_table_id, p_note, p_customer_id
            }
        }

        let iso = ISO8601DateFormatter()
        return try await client.rpc("save_reservation", params: Params(
            p_id: id, p_customer_name: customerName, p_phone: phone,
            p_starts_at: iso.string(from: startsAt), p_ends_at: iso.string(from: endsAt),
            p_covers: covers, p_table_id: tableId, p_note: note,
            p_customer_id: customerId)).execute().value
    }

    /// Cambia lo stato (confermata, no show…).
    /// - Throws: Un errore di rete o dell'RPC.
    public func setStatus(_ id: UUID, _ status: ReservationStatus) async throws {
        struct Params: Encodable { let p_id: UUID; let p_status: String }
        _ = try await client.rpc("set_reservation_status",
            params: Params(p_id: id, p_status: status.rawValue)).execute()
    }

    /// Fa accomodare: segna `arrivata` e apre il conto sul tavolo prenotato.
    /// - Returns: L'ordine aperto.
    /// - Throws: Un errore dell'RPC se manca il tavolo o il ruolo non è abilitato.
    @discardableResult
    public func seat(_ id: UUID, waiterId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_id: UUID
            let p_waiter_id: UUID?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_id, forKey: .p_id)
                try c.encode(p_waiter_id, forKey: .p_waiter_id)
            }
            enum CodingKeys: String, CodingKey { case p_id, p_waiter_id }
        }
        return try await client.rpc("seat_reservation",
            params: Params(p_id: id, p_waiter_id: waiterId)).execute().value
    }
}
