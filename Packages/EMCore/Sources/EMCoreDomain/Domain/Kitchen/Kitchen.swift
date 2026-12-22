public import Foundation

package protocol KitchenBackend: Sendable {
    func lineUpdates(
        department: String
    ) -> AsyncStream<ResourceUpdate<[KitchenLine], EMCoreError>>
    func activeLines(department: String) async throws(EMCoreError) -> [KitchenLine]
    func advance(_ lineID: UUID, to status: OrderLineStatus) async throws(EMCoreError)
    func revert(
        _ lineID: UUID, from current: OrderLineStatus, to previous: OrderLineStatus
    ) async throws(EMCoreError) -> Bool
}

/// Coherent Kitchen Display reads, observation, and line advancement.
public struct Kitchen: Sendable {
    private let backend: any KitchenBackend

    package init(backend: any KitchenBackend) {
        self.backend = backend
    }

    public func lineUpdates(
        department: String
    ) -> AsyncStream<ResourceUpdate<[KitchenLine], EMCoreError>> {
        backend.lineUpdates(department: department)
    }

    public func activeLines(
        department: String
    ) async throws(EMCoreError) -> [KitchenLine] {
        try await backend.activeLines(department: department)
    }

    public func advance(
        _ lineID: UUID,
        to status: OrderLineStatus
    ) async throws(EMCoreError) {
        try await backend.advance(lineID, to: status)
    }

    /// Annulla un tocco sbagliato: la riga torna da `current` a `previous`.
    /// - Returns: `false` se un'altra postazione l'ha già mossa, e non si è scritto.
    public func revert(
        _ lineID: UUID, from current: OrderLineStatus, to previous: OrderLineStatus
    ) async throws(EMCoreError) -> Bool {
        try await backend.revert(lineID, from: current, to: previous)
    }
}
