public import Foundation

package protocol KitchenBackend: Sendable {
    func lineUpdates(
        department: String
    ) -> AsyncStream<ResourceUpdate<[KitchenLine], EMCoreError>>
    func activeLines(department: String) async throws(EMCoreError) -> [KitchenLine]
    func advance(_ lineID: UUID, to status: OrderLineStatus) async throws(EMCoreError)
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
}
