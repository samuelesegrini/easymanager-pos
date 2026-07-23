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

    public func submitOrder(
        submissionId: UUID,
        tableId: UUID,
        covers: Int,
        waiterId: UUID?,
        lines: [NewOrderLine]
    ) async throws -> [OrderLine] {
        struct Params: Encodable {
            let p_submission_id: UUID
            let p_table_id: UUID
            let p_covers: Int
            let p_waiter_id: UUID?
            let p_lines: [NewOrderLine]

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(p_submission_id, forKey: .p_submission_id)
                try container.encode(p_table_id, forKey: .p_table_id)
                try container.encode(p_covers, forKey: .p_covers)
                try container.encode(p_waiter_id, forKey: .p_waiter_id)
                try container.encode(p_lines, forKey: .p_lines)
            }

            private enum CodingKeys: String, CodingKey {
                case p_submission_id, p_table_id, p_covers, p_waiter_id, p_lines
            }
        }

        return try await client.rpc(
            "submit_order",
            params: Params(
                p_submission_id: submissionId,
                p_table_id: tableId,
                p_covers: covers,
                p_waiter_id: waiterId,
                p_lines: lines
            )
        ).execute().value
    }

    public func lines(orderId: UUID) async throws -> [OrderLine] {
        let state = signposter.beginInterval("load order lines", id: signposter.makeSignpostID())
        defer { signposter.endInterval("load order lines", state) }
        return try await client.from("order_lines").select()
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
