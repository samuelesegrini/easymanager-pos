import Foundation
import Supabase

public struct MenuRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func categories() async throws -> [MenuCategory] {
        let state = signposter.beginInterval("load menu categories", id: signposter.makeSignpostID())
        defer { signposter.endInterval("load menu categories", state) }
        return try await client.from("menu_categories").select()
            .order("sort").execute().value
    }

    public func items() async throws -> [MenuItem] {
        let state = signposter.beginInterval("load menu items", id: signposter.makeSignpostID())
        defer { signposter.endInterval("load menu items", state) }
        return try await client.from("menu_items").select()
            .order("sort").execute().value
    }

    public func setSoldOut(itemId: UUID, _ flag: Bool) async throws {
        struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }
        _ = try await client.rpc("set_sold_out",
            params: P(p_item_id: itemId, p_flag: flag)).execute()
    }
}
