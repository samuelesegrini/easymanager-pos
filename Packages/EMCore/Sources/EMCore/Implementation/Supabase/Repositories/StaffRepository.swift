internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// Operazioni sul personale del locale.
struct SupabaseWorkforce: WorkforceBackend {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Il personale in forza, ordinato per nome.
    /// - Returns: I ``Staff`` con ``Staff/active`` a `true`.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    /// Tutte le persone, **anche quelle non più in forza**.
    ///
    /// Distinta da ``activeStaff()``: quella serve a chi deve scegliere chi è al
    /// turno, questa a chi amministra e deve poter riattivare qualcuno che era
    /// stato disattivato.
    /// - Throws: Un errore di rete o di decodifica.
    func allStaff() async throws(EMCoreError) -> [Staff] {
        try await SupabaseFailureTranslation.read(client: client, operation: "workforce.allStaff") {
            try await client.query("staff").select("id, name, permissions, active")
                .order("name").execute().value
        }
    }

    /// Assume una persona, con il suo PIN.
    ///
    /// Il PIN non viaggia mai come hash: lo calcola il server. Il client non ha
    /// più l'update su `pin_hash` (migrazione `00029`), ed è deliberato — un
    /// hash di password deciso da un client significa un PIN di cui nessuno
    /// controlla com'è fatto.
    /// - Returns: L'identificativo della persona creata.
    /// - Throws: `42501` da una postazione non admin, `23514` per un PIN che
    ///   non è almeno quattro cifre, `23502` per un nome vuoto.
    @discardableResult
    func createStaff(name: String, pin: String,
                            permissions: [String] = []) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "workforce.createStaff",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("create_staff", params: RPCParams.postgres([
                "name": name,
                "pin": pin,
                "permissions": permissions,
            ]))
                .execute().value
        }
    }

    /// Cambia il PIN di una persona.
    /// - Throws: `42501` da una postazione non admin, `23514` per un PIN corto,
    ///   `23503` se la persona non esiste.
    func setPin(staffId: UUID, pin: String) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "workforce.setPin",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("set_pin", params: RPCParams.postgres([
                "staff_id": staffId,
                "pin": pin,
            ])).execute()
        }
    }

    /// Aggiorna nome, permessi e stato di una persona.
    ///
    /// Non tocca il PIN: quello passa da ``setPin(staffId:pin:)``.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin.
    func updateStaff(id: UUID, name: String, permissions: [String],
                            active: Bool) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "workforce.updateStaff",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("staff")
                .update(RPCParams([
                    "name": name,
                    "permissions": permissions,
                    "active": active,
                ]))
                .eq("id", value: id).execute()
        }
    }

    func activeStaff() async throws(EMCoreError) -> [Staff] {
        try await SupabaseFailureTranslation.read(client: client, operation: "workforce.activeStaff") {
            try await client.query("staff")
                .select("id, name, permissions, active")
                .eq("active", value: true)
                .order("name").execute().value
        }
    }
}

extension SupabaseWorkforce {
    /// Chiama `action_log_between` (migrazione `00036`).
    func actionLog(from: Date, to: Date) async throws(EMCoreError) -> [ActionLogEntry] {
        try await SupabaseFailureTranslation.read(client: client, operation: "workforce.actionLog") {
            try await client.rpc("action_log_between", params: RPCParams.postgres([
                "from": Date.ISO8601FormatStyle().format(from),
                "to": Date.ISO8601FormatStyle().format(to),
            ]))
                .execute().value
        }
    }
}

extension Workforce {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseWorkforce(client: client))
    }
}

/// L'accesso alla postazione legata alla sessione di autenticazione corrente.
struct StationSettings: Sendable {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Sollevato da ``myStation()`` quando nessuna postazione è legata all'utente.
    struct NoStationForUser: Error {}

    /// La ``Station`` legata all'utente di autenticazione della sessione corrente.
    /// - Returns: La postazione dell'utente accreditato.
    /// - Throws: ``NoStationForUser`` se l'utente non ha una postazione, o un
    ///   errore di rete se la query fallisce.
    func myStation() async throws -> Station {
        let userId = try await client.auth.session.user.id
        let rows: [Station] = try await client.query("stations")
            .select().eq("auth_user_id", value: userId).execute().value
        guard let station = rows.first else { throw NoStationForUser() }
        return station
    }

    /// Cambia le impostazioni di avviso **di questa postazione**.
    ///
    /// Passa da una funzione `security definer` perché la RLS su `stations` è
    /// admin-only: senza, l'iPad della cucina non potrebbe nemmeno abbassarsi il
    /// suono. La funzione tocca solo la riga di chi chiama.
    /// - Parameters:
    ///   - soundEnabled: Se la postazione fa sentire i suoni.
    ///   - hapticsEnabled: Se vibra, dove c'è un motore che lo permetta.
    ///   - volume: Il volume degli avvisi, da 0 a 100.
    /// - Throws: Un errore di rete o dell'RPC.
    func setMyFeedback(soundEnabled: Bool, hapticsEnabled: Bool,
                       volume: Int) async throws {
        _ = try await client.rpc("set_my_station_feedback",
            params: RPCParams.postgres([
                "sound_enabled": soundEnabled,
                "haptics_enabled": hapticsEnabled,
                "sound_volume": volume,
            ])).execute()
    }
}
