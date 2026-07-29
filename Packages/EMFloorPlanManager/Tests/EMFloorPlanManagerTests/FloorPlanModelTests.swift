import Foundation
import Testing
import EMCore
@testable import EMFloorPlanManager

func table(_ name: String, room: UUID, occupied: Bool) -> TableStatus {
    TableStatus(
        tableId: UUID(), roomId: room, name: name, seats: 4,
        posX: 0, posY: 0, shape: "square",
        orderId: occupied ? UUID() : nil,
        covers: occupied ? 2 : nil,
        openedAt: occupied ? Date() : nil,
        occupied: occupied
    )
}

@MainActor @Test func groupsTablesByRoom() {
    let sala = UUID(), dehors = UUID()
    let model = FloorPlanModel()
    model.apply(
        rooms: [Room(id: sala, name: "Sala", sort: 0),
                Room(id: dehors, name: "Dehors", sort: 1)],
        tables: [table("1", room: sala, occupied: false),
                 table("2", room: sala, occupied: true),
                 table("D1", room: dehors, occupied: false)]
    )
    #expect(model.tables(in: sala).map(\.name) == ["1", "2"])
    #expect(model.tables(in: dehors).map(\.name) == ["D1"])
}

@MainActor @Test func selectsFirstRoomAndRepairsStaleSelection() {
    let sala = Room(id: UUID(), name: "Sala", sort: 0)
    let dehors = Room(id: UUID(), name: "Dehors", sort: 1)
    let model = FloorPlanModel()
    model.apply(rooms: [sala, dehors], tables: [])
    #expect(model.selectedRoom == sala)
    model.selectedRoom = dehors
    model.apply(rooms: [sala], tables: [])
    #expect(model.selectedRoom == sala)
}

@MainActor @Test func countsOccupiedTables() {
    let sala = UUID()
    let model = FloorPlanModel()
    model.apply(
        rooms: [Room(id: sala, name: "Sala", sort: 0)],
        tables: [table("1", room: sala, occupied: false),
                 table("2", room: sala, occupied: true),
                 table("3", room: sala, occupied: true)]
    )
    #expect(model.occupiedCount(in: sala) == 2)
}

@MainActor @Test func emptyRoomsLeaveNoSelection() {
    let model = FloorPlanModel()
    model.apply(rooms: [], tables: [])
    #expect(model.selectedRoom == nil)
    #expect(model.tables(in: UUID()).isEmpty)
}
