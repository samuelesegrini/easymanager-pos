public import Foundation

package protocol TablesBackend: Sendable {
    func rooms() async throws(EMCoreError) -> [Room]
    func tableStatus() async throws(EMCoreError) -> [TableStatus]
    func floorUpdates() -> AsyncStream<ResourceUpdate<TableSnapshot, EMCoreError>>
    func saveRoom(id: UUID, name: String, sort: Int) async throws(EMCoreError)
    func deleteRoom(id: UUID) async throws(EMCoreError)
    func saveTable(
        id: UUID,
        roomId: UUID,
        name: String,
        seats: Int,
        posX: Double,
        posY: Double,
        shape: String
    ) async throws(EMCoreError)
    func deleteTable(id: UUID) async throws(EMCoreError)
    func markClean(tableId: UUID) async throws(EMCoreError)
}

/// Floor-plan reads, observation, and administration.
public struct Tables: Sendable {
    private let backend: any TablesBackend

    package init(backend: any TablesBackend) {
        self.backend = backend
    }

    public func rooms() async throws(EMCoreError) -> [Room] {
        try await backend.rooms()
    }

    public func tableStatus() async throws(EMCoreError) -> [TableStatus] {
        try await backend.tableStatus()
    }

    public func floorUpdates() -> AsyncStream<ResourceUpdate<TableSnapshot, EMCoreError>> {
        backend.floorUpdates()
    }

    public func saveRoom(
        id: UUID,
        name: String,
        sort: Int
    ) async throws(EMCoreError) {
        try await backend.saveRoom(id: id, name: name, sort: sort)
    }

    public func deleteRoom(id: UUID) async throws(EMCoreError) {
        try await backend.deleteRoom(id: id)
    }

    public func saveTable(
        id: UUID,
        roomId: UUID,
        name: String,
        seats: Int,
        posX: Double,
        posY: Double,
        shape: String
    ) async throws(EMCoreError) {
        try await backend.saveTable(
            id: id,
            roomId: roomId,
            name: name,
            seats: seats,
            posX: posX,
            posY: posY,
            shape: shape
        )
    }

    public func deleteTable(id: UUID) async throws(EMCoreError) {
        try await backend.deleteTable(id: id)
    }

    /// Il tavolo è stato sparecchiato (sala, cassa e admin).
    public func markClean(tableId: UUID) async throws(EMCoreError) {
        try await backend.markClean(tableId: tableId)
    }
}
