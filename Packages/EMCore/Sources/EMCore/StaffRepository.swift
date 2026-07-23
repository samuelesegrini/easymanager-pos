import Foundation
import Supabase

/// L'accesso al personale su Supabase.
public struct StaffRepository: Sendable {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) { self.client = client }

    /// Il personale in forza, ordinato per nome.
    /// - Returns: I ``Staff`` con ``Staff/active`` a `true`.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func activeStaff() async throws -> [Staff] {
        try await client.from("staff")
            .select("id, name, permissions, active")
            .eq("active", value: true)
            .order("name").execute().value
    }
}

/// L'accesso alla postazione legata alla sessione di autenticazione corrente.
public struct StationRepository: Sendable {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) { self.client = client }

    /// Sollevato da ``myStation()`` quando nessuna postazione è legata all'utente.
    public struct NoStationForUser: Error {}

    /// La ``Station`` legata all'utente di autenticazione della sessione corrente.
    /// - Returns: La postazione dell'utente accreditato.
    /// - Throws: ``NoStationForUser`` se l'utente non ha una postazione, o un
    ///   errore di rete se la query fallisce.
    public func myStation() async throws -> Station {
        let userId = try await client.auth.session.user.id
        let rows: [Station] = try await client.from("stations")
            .select().eq("auth_user_id", value: userId).execute().value
        guard let station = rows.first else { throw NoStationForUser() }
        return station
    }
}
