package protocol IntegrationsBackend: Sendable {
    func recentEvents(limit: Int) async throws(EMCoreError) -> [IntegrationEvent]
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
}
