import Foundation
import Supabase

/// Un evento ricevuto da un portale esterno, come registrato nel diario.
///
/// È la finestra su un sistema che per definizione riceve cose che non controlli:
/// senza questo, un import fallito sarebbe invisibile.
public struct WebhookEvent: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il portale (`deliverect`, `thefork`, `google`).
    public let source: String
    /// L'identificativo dell'evento secondo il portale.
    public let externalId: String
    /// Il tipo di evento (`order.created`, `reservation.created`).
    public let kind: String
    public let receivedAt: Date
    /// Quando è stato lavorato; `nil` se è ancora in sospeso.
    public let processedAt: Date?
    /// L'errore, se la lavorazione è fallita.
    public let error: String?

    /// Lo stato leggibile: fatto, fallito, o ancora da lavorare.
    public var isFailed: Bool { error != nil }
    public var isPending: Bool { processedAt == nil && error == nil }

    enum CodingKeys: String, CodingKey {
        case id, source, kind, error
        case externalId = "external_id"
        case receivedAt = "received_at"
        case processedAt = "processed_at"
    }
}

/// La lettura del diario delle integrazioni (solo admin, per policy).
public struct IntegrationsRepository: Sendable {
    let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    /// Gli ultimi eventi ricevuti, dal più recente.
    /// - Parameter limit: Quanti eventi leggere.
    public func recentEvents(limit: Int = 50) async throws -> [WebhookEvent] {
        try await client.from("webhook_events")
            .select("id,source,external_id,kind,received_at,processed_at,error")
            .order("received_at", ascending: false)
            .limit(limit)
            .execute().value
    }
}

#if DEBUG
public extension WebhookEvent {
    static func preview(_ source: String, kind: String = "order.created",
                        error: String? = nil, processed: Bool = true) -> WebhookEvent {
        WebhookEvent(id: UUID(), source: source, externalId: "EXT-\(Int.random(in: 100...999))",
                     kind: kind, receivedAt: Date(),
                     processedAt: processed ? Date() : nil, error: error)
    }

    static let previewList: [WebhookEvent] = [
        .preview("deliverect"),
        .preview("thefork", kind: "reservation.created"),
        .preview("deliverect", error: "piatto esterno non mappato: SKU-9"),
        .preview("google", kind: "reservation.created", processed: false),
    ]
}
#endif
