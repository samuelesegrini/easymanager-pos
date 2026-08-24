#if DEBUG
package import Foundation
package import EMFloorPlan

package extension Room {
    static let previewSala = Room(id: UUID(), name: "Sala", sort: 0)
    static let previewDehors = Room(id: UUID(), name: "Dehors", sort: 1)
}

package extension FloorTable {
    static func preview(
        _ name: String,
        seats: Int,
        occupied: Bool,
        covers: Int? = nil,
        room: UUID = Room.previewSala.id,
        isCounter: Bool = false
    ) -> FloorTable {
        FloorTable(
            tableId: UUID(), roomId: room, name: name, seats: seats,
            posX: 0, posY: 0, shape: "square",
            orderId: occupied ? UUID() : nil,
            covers: occupied ? (covers ?? seats) : nil,
            openedAt: occupied ? Date() : nil,
            occupied: occupied,
            isCounter: isCounter
        )
    }

    static let previewMix: [FloorTable] = [
        .preview("1", seats: 2, occupied: false),
        .preview("2", seats: 4, occupied: true, covers: 3),
        .preview("3", seats: 4, occupied: false),
        .preview("4", seats: 6, occupied: true, covers: 6),
        .preview("5", seats: 2, occupied: false),
    ]
}
#endif
