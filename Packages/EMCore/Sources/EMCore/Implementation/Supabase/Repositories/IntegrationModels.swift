internal import EMCoreDomain
import Foundation
import Supabase

struct IntegrationEventRecord: Decodable, Sendable {
    let id: UUID
    let source: String
    let externalId: String
    let kind: String
    let receivedAt: Date
    let processedAt: Date?
    let error: String?

    var domain: IntegrationEvent {
        IntegrationEvent(
            id: id,
            source: source,
            externalId: externalId,
            kind: kind,
            receivedAt: receivedAt,
            processedAt: processedAt,
            error: error
        )
    }
}

/// La lettura del diario delle integrazioni (solo admin, per policy).
struct SupabaseIntegrations: IntegrationsBackend {
    let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    /// Gli ultimi eventi ricevuti, dal più recente.
    /// - Parameter limit: Quanti eventi leggere.
    func recentEvents(limit: Int) async throws(EMCoreError) -> [IntegrationEvent] {
        try await SupabaseFailureTranslation.read(client: client, operation: "integrations.recentEvents") {
            let records: [IntegrationEventRecord] = try await client.from("webhook_events")
                .select("id,source,external_id,kind,received_at,processed_at,error")
                .order("received_at", ascending: false)
                .limit(limit)
                .execute().value
            return records.map(\.domain)
        }
    }
}

extension Integrations {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseIntegrations(client: client))
    }
}
