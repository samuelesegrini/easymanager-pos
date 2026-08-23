import Foundation
import Testing
import EMCoreDomain
@testable import EMFloorPlanManager

/// La mappa di sala non disegna il banco: i suoi "tavoli" sono gli slot dove la
/// cassa parcheggia gli scontrini, e in sala sarebbero solo rumore.
@Suite("Sale banco")
@MainActor
struct CounterRoomTests {
    @Test("La mappa di sala non disegna le sale di banco né i loro slot")
    func hidesCounterRooms() {
        let sala = Room(id: UUID(), name: "Sala", sort: 0)
        let banco = Room(id: UUID(), name: "Banco", sort: 1, isCounter: true)
        let tavolo = TableStatus.preview("1", seats: 2, occupied: false, room: sala.id)
        let slot = TableStatus.preview("B1", seats: 1, occupied: true,
                                       room: banco.id, isCounter: true)

        let model = FloorPlanModel()
        model.apply(rooms: [sala, banco], tables: [tavolo, slot])

        #expect(model.rooms.map(\.id) == [sala.id])
        #expect(model.allTables.map(\.name) == ["1"])
    }

    @Test("La sala selezionata non può finire sul banco")
    func selectionNeverLandsOnCounter() {
        // `apply` sceglie la prima sala quando la selezione non è valida: se il
        // banco restasse in elenco e fosse il primo, la sala si aprirebbe sugli
        // slot di parcheggio.
        let banco = Room(id: UUID(), name: "Banco", sort: 0, isCounter: true)
        let sala = Room(id: UUID(), name: "Sala", sort: 1)

        let model = FloorPlanModel()
        model.apply(rooms: [banco, sala], tables: [])

        #expect(model.selectedRoom?.id == sala.id)
    }

    @Test("Senza sale di banco la mappa resta quella di prima")
    func keepsEverythingWhenNoCounter() {
        let sala = Room(id: UUID(), name: "Sala", sort: 0)
        let model = FloorPlanModel()
        model.apply(rooms: [sala], tables: TableStatus.previewMix)
        #expect(model.allTables.count == TableStatus.previewMix.count)
        #expect(model.rooms.count == 1)
    }
}
