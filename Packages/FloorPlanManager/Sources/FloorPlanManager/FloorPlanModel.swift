import Foundation
import Observation
import EMCore

@Observable
@MainActor
public final class FloorPlanModel {
    public private(set) var rooms: [Room] = []
    public private(set) var allTables: [TableStatus] = []
    public var selectedRoom: Room?
    public var lastError: String?

    public init() {}

    public func apply(rooms: [Room], tables: [TableStatus]) {
        self.rooms = rooms
        allTables = tables
        if selectedRoom == nil || !rooms.contains(where: { $0.id == selectedRoom?.id }) {
            selectedRoom = rooms.first
        }
    }

    public func load(using repository: TableRepository) async {
        do {
            async let loadedRooms = repository.rooms()
            async let loadedTables = repository.tableStatus()
            apply(rooms: try await loadedRooms, tables: try await loadedTables)
            lastError = nil
        } catch {
            lastError = "Sala non aggiornata: \(error.localizedDescription)"
        }
    }

    public func tables(in roomId: UUID) -> [TableStatus] {
        allTables.filter { $0.roomId == roomId }
    }

    public func occupiedCount(in roomId: UUID) -> Int {
        tables(in: roomId).count(where: \.occupied)
    }
}
