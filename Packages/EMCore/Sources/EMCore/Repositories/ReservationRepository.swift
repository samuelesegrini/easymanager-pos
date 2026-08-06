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

    /// Gli istanti di inizio e fine viaggiano in ISO8601. Statico perché
    /// costruire un formatter a ogni chiamata costa, e queste sono chiamate
    /// dell'agenda, non del caricamento iniziale.
    ///
    /// `Date.ISO8601FormatStyle` e non `ISO8601DateFormatter`: il secondo non è
    /// `Sendable`, quindi come `static let` non compila in Swift 6 — e farlo
    /// passare con `nonisolated(unsafe)` sarebbe una promessa di thread-safety
    /// che Apple non documenta. Le due forme producono la stessa identica
    /// stringa (verificato: `2026-08-06T07:42:17Z` da entrambe), che è quanto
    /// serve, perché questa stringa finisce in un filtro PostgREST.
    private static let iso = Date.ISO8601FormatStyle()

    /// Le prenotazioni di un giorno (fuso del dispositivo), in ordine di orario.
    /// - Parameter date: Un istante qualunque dentro il giorno voluto.
    /// - Returns: Le ``Reservation`` che iniziano in quel giorno.
    /// - Throws: Un errore di rete o di decodifica.
    public func day(_ date: Date) async throws -> [Reservation] {
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: date)
        let to = calendar.date(byAdding: .day, value: 1, to: from) ?? from
        return try await client.from("reservations_day").select()
            .gte("starts_at", value: Self.iso.format(from))
            .lt("starts_at", value: Self.iso.format(to))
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
        try await client.rpc("save_reservation", params: RPCParams([
            "p_id": id,
            "p_customer_name": customerName,
            "p_phone": phone,
            "p_starts_at": Self.iso.format(startsAt),
            "p_ends_at": Self.iso.format(endsAt),
            "p_covers": covers,
            "p_table_id": tableId,
            "p_note": note,
            "p_customer_id": customerId,
        ])).execute().value
    }

    /// Cambia lo stato (confermata, no show…).
    /// - Throws: Un errore di rete o dell'RPC.
    public func setStatus(_ id: UUID, _ status: ReservationStatus) async throws {
        _ = try await client.rpc("set_reservation_status", params: RPCParams([
            "p_id": id,
            "p_status": status.rawValue,
        ])).execute()
    }

    /// Fa accomodare: segna `arrivata` e apre il conto sul tavolo prenotato.
    /// - Returns: L'ordine aperto.
    /// - Throws: Un errore dell'RPC se manca il tavolo o il ruolo non è abilitato.
    @discardableResult
    public func seat(_ id: UUID, waiterId: UUID?) async throws -> UUID {
        try await client.rpc("seat_reservation", params: RPCParams([
            "p_id": id,
            "p_waiter_id": waiterId,
        ])).execute().value
    }
}
