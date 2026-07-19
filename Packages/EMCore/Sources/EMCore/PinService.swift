import Foundation
import Supabase

public struct PinService: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    /// Il PIN viaggia solo verso la RPC; l'hash non lascia mai il server.
    public func verify(staffId: UUID, pin: String) async throws -> Bool {
        struct Params: Encodable { let p_staff_id: UUID; let p_pin: String }
        return try await client
            .rpc("verify_pin", params: Params(p_staff_id: staffId, p_pin: pin))
            .execute().value
    }
}
