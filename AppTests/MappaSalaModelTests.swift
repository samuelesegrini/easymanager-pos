import Foundation
import Testing
import EMCoreDomain
import EMDesignSystem
@testable import EasyManager

/// Una sala che registra le posizioni salvate e può rifiutare un tavolo.
private final class PiantaDoppia: FloorAdminData, @unchecked Sendable {
    private(set) var salvati: [(id: UUID, name: String, seats: Int, x: Double, y: Double, shape: String)] = []
    var rifiuta: Set<UUID> = []

    func layout() async throws(AdminDataFailure) -> FloorLayout { FloorLayout() }
    func rooms() async throws(AdminDataFailure) -> [Room] { [] }
    func openTables() async throws(AdminDataFailure) -> [TableStatus] { [] }
    func saveRoom(id: UUID, name: String, sort: Int) async throws(AdminDataFailure) {}
    func deleteRoom(id: UUID) async throws(AdminDataFailure) {}
    func saveTable(
        id: UUID, roomID: UUID, name: String, seats: Int,
        posX: Double, posY: Double, shape: String
    ) async throws(AdminDataFailure) {
        if rifiuta.contains(id) { throw .rejected("permesso negato") }
        salvati.append((id, name, seats, posX, posY, shape))
    }
    func deleteTable(id: UUID) async throws(AdminDataFailure) {}
    func setCoverCharge(roomID: UUID, cents: Int) async throws(AdminDataFailure) {}
    func setCounterRoom(roomID: UUID, isCounter: Bool) async throws(AdminDataFailure) {}
}

private let sala = Room(id: UUID(), name: "Sala", sort: 0)

private func tavolo(_ nome: String, x: Double, y: Double, sala: Room = sala, shape: String = "square") -> TableStatus {
    TableStatus(tableId: UUID(), roomId: sala.id, name: nome, seats: 4,
                posX: x, posY: y, shape: shape, orderId: nil,
                covers: nil, openedAt: nil, occupied: false)
}

@MainActor
@Suite("Pianta della sala")
struct MappaSalaModelTests {
    @Test("Mostra solo i tavoli della sala")
    func onlyTablesOfTheRoom() {
        let dehors = Room(id: UUID(), name: "Dehors", sort: 1)
        let model = MappaSalaModel(tables: PiantaDoppia(), sala: sala,
                                   tavoli: [tavolo("1", x: 0, y: 0), tavolo("D1", x: 0, y: 0, sala: dehors)])
        #expect(model.tavoli.map(\.name) == ["1"])
    }

    @Test("Uno spostamento si aggancia alla griglia e resta dentro la pianta")
    func snapsAndClamps() {
        let uno = tavolo("1", x: 100, y: 100)
        let model = MappaSalaModel(tables: PiantaDoppia(), sala: sala, tavoli: [uno])

        model.sposta(uno, a: .init(x: 343.7, y: 96))
        #expect(model.posizione(uno) == .init(x: 340, y: 100))

        model.sposta(uno, a: .init(x: -40, y: 2600))
        #expect(model.posizione(uno) == .init(x: 0, y: 2000))
    }

    @Test("Riportarlo dov'era non è una modifica")
    func movingBackIsNotAChange() {
        let uno = tavolo("1", x: 100, y: 100)
        let model = MappaSalaModel(tables: PiantaDoppia(), sala: sala, tavoli: [uno])
        model.sposta(uno, a: .init(x: 200, y: 100))
        #expect(model.haModifiche)
        model.sposta(uno, a: .init(x: 101, y: 99))
        #expect(!model.haModifiche)
    }

    @Test("Si salvano solo i tavoli spostati, con nome, posti e forma intatti")
    func savesOnlyMovedTables() async {
        let store = PiantaDoppia()
        let uno = tavolo("1", x: 100, y: 100, shape: "round")
        let due = tavolo("2", x: 300, y: 100)
        let model = MappaSalaModel(tables: store, sala: sala, tavoli: [uno, due])

        model.sposta(uno, a: .init(x: 150, y: 220))
        await model.salva()

        #expect(store.salvati.count == 1)
        #expect(store.salvati.first?.id == uno.tableId)
        #expect(store.salvati.first?.name == "1")
        #expect(store.salvati.first?.shape == "round")
        #expect(store.salvati.first?.x == 150 && store.salvati.first?.y == 220)
        #expect(!model.haModifiche)
        #expect(model.avviso?.kind == .conferma)
    }

    @Test("Un tavolo rifiutato resta da salvare, gli altri no")
    func partialFailureKeepsTheRest() async {
        let store = PiantaDoppia()
        let uno = tavolo("1", x: 100, y: 100)
        let due = tavolo("2", x: 300, y: 100)
        store.rifiuta = [due.tableId]
        let model = MappaSalaModel(tables: store, sala: sala, tavoli: [uno, due])

        model.sposta(uno, a: .init(x: 120, y: 100))
        model.sposta(due, a: .init(x: 320, y: 100))
        await model.salva()

        #expect(model.modificati == [due.tableId])
        #expect(model.posizione(due) == .init(x: 320, y: 100))
        #expect(model.avviso?.kind == .errore)

        // Annullare riporta il rifiutato dov'era, e il salvato dove è stato salvato.
        model.annulla()
        #expect(model.posizione(due) == .init(x: 300, y: 100))
        #expect(model.posizione(uno) == .init(x: 120, y: 100))
    }
}
