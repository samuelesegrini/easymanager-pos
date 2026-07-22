import Foundation
import Supabase

public struct OrderRepository: Sendable {
    let client: SupabaseClient

    public init(client: SupabaseClient) {
        self.client = client
    }

    public func openOrder(tableId: UUID, covers: Int, waiterId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_table_id: UUID
            let p_covers: Int
            let p_waiter_id: UUID?

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(p_table_id, forKey: .p_table_id)
                try container.encode(p_covers, forKey: .p_covers)
                try container.encode(p_waiter_id, forKey: .p_waiter_id)
            }

            private enum CodingKeys: String, CodingKey {
                case p_table_id, p_covers, p_waiter_id
            }
        }

        return try await client.rpc(
            "open_order",
            params: Params(p_table_id: tableId, p_covers: covers, p_waiter_id: waiterId)
        ).execute().value
    }

    public func addLines(orderId: UUID, _ lines: [NewOrderLine]) async throws {
        struct Row: Encodable {
            let order_id: UUID
            let menu_item_id: UUID
            let quantity: Int
            let variants: [OrderVariant]
            let note: String?
            let course: Int
        }

        let rows = lines.map {
            Row(order_id: orderId, menu_item_id: $0.menuItemId,
                quantity: $0.quantity, variants: $0.variants,
                note: $0.note, course: $0.course)
        }
        guard !rows.isEmpty else { return }
        _ = try await client.from("order_lines").insert(rows).execute()
    }

    public func lines(orderId: UUID) async throws -> [OrderLine] {
        try await client.from("order_lines").select()
            .eq("order_id", value: orderId)
            .order("course").order("created_at").execute().value
    }

    public func closeOrder(_ orderId: UUID) async throws {
        struct Patch: Encodable {
            let status: String
            let closed_at: String
        }

        _ = try await client.from("orders")
            .update(Patch(status: "chiuso", closed_at: ISO8601DateFormatter().string(from: Date())))
            .eq("id", value: orderId).execute()
    }
}
