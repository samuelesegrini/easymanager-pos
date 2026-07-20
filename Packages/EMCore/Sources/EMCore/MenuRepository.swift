import Foundation
@_exported import Supabase

public struct MenuRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func categories() async throws -> [MenuCategory] {
        try await client.from("menu_categories").select()
            .order("sort").execute().value
    }

    public func items() async throws -> [MenuItem] {
        try await client.from("menu_items").select()
            .order("sort").execute().value
    }

    public func setSoldOut(itemId: UUID, _ flag: Bool) async throws {
        struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }
        _ = try await client.rpc("set_sold_out",
            params: P(p_item_id: itemId, p_flag: flag)).execute()
    }
}
