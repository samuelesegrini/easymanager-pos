public import Foundation

package protocol IntegrationsBackend: Sendable {
    func recentEvents(limit: Int) async throws(EMCoreError) -> [IntegrationEvent]
    func itemsToMap() async throws(EMCoreError) -> [ExternalItemToMap]
    func mapItem(source: String, externalRef: String, menuItemId: UUID) async throws(EMCoreError)
    func retry(eventId: UUID) async throws(EMCoreError) -> RetryOutcome
}

/// The external-integration event journal.
public struct Integrations: Sendable {
    private let backend: any IntegrationsBackend

    package init(backend: any IntegrationsBackend) {
        self.backend = backend
    }

    public func recentEvents(
        limit: Int = 50
    ) async throws(EMCoreError) -> [IntegrationEvent] {
        try await backend.recentEvents(limit: limit)
    }

    /// I codici dei portali che hanno fatto fallire un ordine e che la mappa
    /// non conosce ancora (vista `external_items_to_map`, migrazione `00037`).
    public func itemsToMap() async throws(EMCoreError) -> [ExternalItemToMap] {
        try await backend.itemsToMap()
    }

    /// Lega il codice di un portale a un piatto del menù (solo admin). Se il
    /// codice era già mappato, la mappa si aggiorna.
    public func mapItem(source: String, externalRef: String, menuItemId: UUID) async throws(EMCoreError) {
        try await backend.mapItem(source: source, externalRef: externalRef, menuItemId: menuItemId)
    }

    /// Riprova l'import di un evento fallito, dalla richiesta che la Edge
    /// Function ha registrato (`retry_webhook_event`, solo admin). L'esito
    /// torna come valore e resta scritto sull'evento.
    public func retry(eventId: UUID) async throws(EMCoreError) -> RetryOutcome {
        try await backend.retry(eventId: eventId)
    }
}
