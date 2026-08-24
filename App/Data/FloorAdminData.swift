import Foundation
import EMCore
import EMCoreDomain

/// Sale e tavoli insieme: un tavolo senza la sua sala non si sa dove disegnarlo.
struct FloorLayout: Sendable, Equatable {
    var rooms: [Room] = []
    var tables: [TableStatus] = []
}

/// La superficie della sala posseduta dall'app.
///
/// Il coperto e lo slot di banco stanno qui, non nel menù: sono proprietà di una
/// sala. Che EMCore li scriva passando dal proprio modulo del menù è un
/// dettaglio dell'adapter, e l'app lo traduce al confine.
protocol FloorAdminData: Sendable {
    func layout() async throws(AdminDataFailure) -> FloorLayout
    func rooms() async throws(AdminDataFailure) -> [Room]
    func openTables() async throws(AdminDataFailure) -> [TableStatus]

    func saveRoom(id: UUID, name: String, sort: Int) async throws(AdminDataFailure)
    func deleteRoom(id: UUID) async throws(AdminDataFailure)
    func saveTable(
        id: UUID, roomID: UUID, name: String, seats: Int,
        posX: Double, posY: Double, shape: String
    ) async throws(AdminDataFailure)
    func deleteTable(id: UUID) async throws(AdminDataFailure)

    func setCoverCharge(roomID: UUID, cents: Int) async throws(AdminDataFailure)
    func setCounterRoom(roomID: UUID, isCounter: Bool) async throws(AdminDataFailure)
}

/// Adapter EMCore per la superficie della sala.
struct EMCoreFloorAdminData: FloorAdminData {
    let tables: Tables
    /// Il coperto e lo slot di banco vivono sul modulo del menù di EMCore.
    let menu: MenuCatalog

    func layout() async throws(AdminDataFailure) -> FloorLayout {
        do {
            async let rooms = tables.rooms()
            async let statuses = tables.tableStatus()
            return try await FloorLayout(rooms: rooms, tables: statuses)
        } catch let failure as EMCoreError {
            throw AdminDataFailure(failure)
        } catch {
            throw .invalidResponse("floor-layout")
        }
    }

    func rooms() async throws(AdminDataFailure) -> [Room] {
        try await admin { try await tables.rooms() }
    }

    func openTables() async throws(AdminDataFailure) -> [TableStatus] {
        try await admin { try await tables.tableStatus() }
    }

    func saveRoom(id: UUID, name: String, sort: Int) async throws(AdminDataFailure) {
        try await admin { try await tables.saveRoom(id: id, name: name, sort: sort) }
    }

    func deleteRoom(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await tables.deleteRoom(id: id) }
    }

    func saveTable(
        id: UUID, roomID: UUID, name: String, seats: Int,
        posX: Double, posY: Double, shape: String
    ) async throws(AdminDataFailure) {
        try await admin {
            try await tables.saveTable(
                id: id, roomId: roomID, name: name, seats: seats,
                posX: posX, posY: posY, shape: shape
            )
        }
    }

    func deleteTable(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await tables.deleteTable(id: id) }
    }

    func setCoverCharge(roomID: UUID, cents: Int) async throws(AdminDataFailure) {
        try await admin { try await menu.setCoverCharge(roomId: roomID, cents: cents) }
    }

    func setCounterRoom(roomID: UUID, isCounter: Bool) async throws(AdminDataFailure) {
        try await admin { try await menu.setCounterRoom(roomId: roomID, isCounter: isCounter) }
    }
}
