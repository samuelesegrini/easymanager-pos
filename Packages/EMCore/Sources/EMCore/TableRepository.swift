import Foundation
import Supabase

public struct TableRepository: Sendable {
    let client: SupabaseClient

    public init(client: SupabaseClient) {
        self.client = client
    }

    public func rooms() async throws -> [Room] {
        try await client.from("rooms").select().order("sort").execute().value
    }

    public func tableStatus() async throws -> [TableStatus] {
        try await client.from("table_status").select()
            .order("room_id").order("name").execute().value
    }
}
