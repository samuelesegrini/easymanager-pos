import Foundation
import Testing
import EMCoreDomain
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

private struct ScriptedFloorPlanData: FloorPlanData {
    let stream: AsyncStream<FloorPlanUpdate>

    func updates() -> AsyncStream<FloorPlanUpdate> { stream }
}

@MainActor
@Test func typedUpdatesKeepTheLastSnapshotWhenObservationBecomesStale() async {
    let room = Room(id: UUID(), name: "Sala", sort: 0)
    let current = FloorPlanSnapshot(
        rooms: [room],
        tables: [table("1", room: room.id, occupied: true)]
    )
    let (stream, continuation) = AsyncStream.makeStream(of: FloorPlanUpdate.self)
    continuation.yield(.current(current))
    continuation.yield(.stale(current, .unavailable))

    let model = FloorPlanModel()
    await model.start(using: ScriptedFloorPlanData(stream: stream))
    await Task.yield()

    #expect(model.allTables == current.tables)
    #expect(model.isStale)
    #expect(model.lastFailure == .unavailable)
    model.stopUpdates()
}

/// Il ritorno cucina→sala (spec §5 flusso 2), che la review trasversale ha trovato
/// mancante: la mappa deve dire quanti piatti aspettano al passe.
struct PassBadgeTests {
    @MainActor
    @Test func countsReadyDishesPerRoom() {
        let sala = Room.previewSala
        let model = FloorPlanModel()
        model.apply(rooms: [sala], tables: [
            TableStatus(tableId: UUID(), roomId: sala.id, name: "1", seats: 4,
                        posX: 0, posY: 0, shape: "square", orderId: UUID(), covers: 2,
                        openedAt: Date(), occupied: true, readyCount: 2),
            TableStatus(tableId: UUID(), roomId: sala.id, name: "2", seats: 2,
                        posX: 0, posY: 0, shape: "round", orderId: nil, covers: nil,
                        openedAt: nil, occupied: false),
        ])
        #expect(model.readyCount(in: sala.id) == 2)
    }

    @Test func aTableStatusWithoutTheColumnDegradesToZero() throws {
        // Database non ancora migrato: la sala deve funzionare senza badge, non
        // fallire la decodifica di tutta la mappa.
        let json = """
        {"table_id":"\(UUID())","room_id":"\(UUID())","name":"7","seats":4,
         "pos_x":0,"pos_y":0,"shape":"square","occupied":false}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let decoded = try decoder.decode(TableStatus.self, from: Data(json.utf8))
        #expect(decoded.readyCount == 0)
    }
}
