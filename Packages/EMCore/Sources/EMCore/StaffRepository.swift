import Foundation
import Supabase

public struct StaffRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func activeStaff() async throws -> [Staff] {
        try await client.from("staff")
            .select("id, name, permissions, active")
            .eq("active", value: true)
            .order("name").execute().value
    }
}

public struct StationRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public struct NoStationForUser: Error {}

    /// La riga stations legata all'utente auth della sessione corrente.
    public func myStation() async throws -> Station {
        let userId = try await client.auth.session.user.id
        let rows: [Station] = try await client.from("stations")
            .select().eq("auth_user_id", value: userId).execute().value
        guard let station = rows.first else { throw NoStationForUser() }
        return station
    }
}
