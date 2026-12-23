internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// L'accesso all'agenda prenotazioni.
///
/// Le scritture passano da RPC: il vincolo anti-sovrapposizione vive nel database
/// e va incontrato lì, non aggirato con un insert diretto. Quando due postazioni
/// prenotano lo stesso tavolo nella stessa fascia, la seconda riceve un errore —
/// è la difesa, non un caso limite da nascondere.
struct SupabaseReservations: ReservationsBackend {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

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
    func day(_ date: Date) async throws(EMCoreError) -> [Reservation] {
        try await SupabaseFailureTranslation.read(client: client, operation: "reservations.day") {
            let calendar = Calendar.current
            let from = calendar.startOfDay(for: date)
            let to = calendar.date(byAdding: .day, value: 1, to: from) ?? from
            return try await client.query("reservations_day").select()
                .gte("starts_at", value: Self.iso.format(from))
                .lt("starts_at", value: Self.iso.format(to))
                .order("starts_at").execute().value
        }
    }

    func agenda(day: Date) async throws(EMCoreError) -> ReservationAgenda {
        async let reservationsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [Reservation] in
            try await self.day(day)
        }
        async let tablesResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [TableStatus] in
            try await SupabaseTables(client: client).tableStatus()
        }
        return try await ReservationAgenda(
            reservations: reservationsResult.get(),
            tables: tablesResult.get()
        )
    }

    /// Crea (`id` nil) o aggiorna una prenotazione.
    /// - Returns: L'identificativo della prenotazione salvata.
    /// - Throws: L'errore dell'RPC; in particolare la violazione del vincolo se il
    ///   tavolo è già prenotato in una finestra che si accavalla.
    @discardableResult
    func save(id: UUID?, customerName: String, phone: String?,
                     startsAt: Date, endsAt: Date, covers: Int, tableId: UUID?,
                     note: String?, customerId: UUID?) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.save",
            disposition: .mayHaveCommitted
        ) {
            let encodedStart = Self.iso.format(startsAt)
            let encodedEnd = Self.iso.format(endsAt)
            return try await client.rpc(
                "save_reservation",
                params: RPCParams.postgres([
                    "id": id,
                    "customer_name": customerName,
                    "phone": phone,
                    "starts_at": encodedStart,
                    "ends_at": encodedEnd,
                    "covers": covers,
                    "table_id": tableId,
                    "note": note,
                    "customer_id": customerId,
                ])
            ).execute().value
        }
    }

    /// Cambia lo stato (confermata, no show…).
    /// - Throws: Un errore di rete o dell'RPC.
    func setStatus(_ id: UUID, _ status: ReservationStatus) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.setStatus",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("set_reservation_status", params: RPCParams.postgres([
                "id": id,
                "status": status,
            ])).execute()
        }
    }

    /// Fa accomodare: segna `arrivata` e apre il conto sul tavolo prenotato.
    /// - Returns: L'ordine aperto.
    /// - Throws: Un errore dell'RPC se manca il tavolo o il ruolo non è abilitato.
    @discardableResult
    func seat(_ id: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.seat",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("seat_reservation", params: RPCParams.postgres([
                "id": id,
                "waiter_id": waiterId,
            ])).execute().value
        }
    }
}

extension SupabaseReservations {
    private struct Impostazioni: Codable { let maxCovers: Int? }

    func capacity() async throws(EMCoreError) -> Int? {
        try await SupabaseFailureTranslation.read(client: client, operation: "reservations.capacity") {
            let righe: [Impostazioni] = try await client.query("reservation_settings")
                .select("max_covers").limit(1).execute().value
            return righe.first?.maxCovers
        }
    }

    func setCapacity(_ maxCovers: Int?) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.setCapacity",
            disposition: .mayHaveCommitted
        ) {
            // `update` senza filtro non passa da PostgREST: la riga e' una sola
            // e la chiave e' `true`.
            _ = try await client.query("reservation_settings")
                .update(RPCParams(["max_covers": maxCovers]))
                .eq("id", value: true)
                .execute()
        }
    }
}

// MARK: - Il servizio (00054)

extension SupabaseReservations {
    func stays() async throws(EMCoreError) -> [StayEstimate] {
        try await SupabaseFailureTranslation.read(client: client, operation: "reservations.stays") {
            try await client.rpc("stay_estimates").execute().value
        }
    }

    func setStay(minCovers: Int, minutes: Int?) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.setStay",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("set_stay", params: RPCParams.postgres([
                "min_covers": minCovers,
                "minutes": minutes,
            ])).execute()
        }
    }

    func waitlist() async throws(EMCoreError) -> [WaitlistEntry] {
        try await SupabaseFailureTranslation.read(client: client, operation: "reservations.waitlist") {
            try await client.rpc("waitlist").execute().value
        }
    }

    func joinWaitlist(
        id: UUID, name: String, covers: Int, phone: String?, note: String?
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.joinWaitlist",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("join_waitlist", params: RPCParams.postgres([
                "id": id,
                "name": name,
                "covers": covers,
                "phone": phone,
                "note": note,
            ])).execute()
        }
    }

    func leaveWaitlist(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.leaveWaitlist",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("leave_waitlist", params: RPCParams.postgres([
                "id": id,
            ])).execute()
        }
    }

    func seatWaitlist(id: UUID, tableId: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "reservations.seatWaitlist",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("seat_waitlist", params: RPCParams.postgres([
                "id": id,
                "table_id": tableId,
                "waiter_id": waiterId,
            ])).execute().value
        }
    }

    func serviceSheet(from: Date, to: Date) async throws(EMCoreError) -> [ServiceSheetRow] {
        try await SupabaseFailureTranslation.read(client: client, operation: "reservations.serviceSheet") {
            try await client.rpc("service_sheet", params: RPCParams.postgres([
                "from": Self.iso.format(from), "to": Self.iso.format(to),
            ])).execute().value
        }
    }

    func guests(orderId: UUID) async throws(EMCoreError) -> [SeatedGuest] {
        try await SupabaseFailureTranslation.read(client: client, operation: "reservations.guests") {
            try await client.rpc("order_guest", params: RPCParams.postgres(["order_id": orderId])).execute().value
        }
    }
}

extension Reservations {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseReservations(client: client))
    }
}
