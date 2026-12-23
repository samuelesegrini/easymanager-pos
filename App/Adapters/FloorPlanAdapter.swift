import Foundation
import EMCoreDomain
import EMFloorPlan

/// La sala di EMCore vista dal pacchetto della mappa tavoli.
struct EMCoreFloorPlanData: FloorPlanData {
    let tables: Tables

    func updates() -> AsyncStream<FloorPlanUpdate> {
        tables.floorUpdates().bridgedToEssentials(
            value: FloorPlanSnapshot.init,
            failure: FloorPlanDataFailure.init
        )
    }
}

extension FloorPlanSnapshot {
    init(_ snapshot: TableSnapshot) {
        self.init(
            rooms: snapshot.rooms.map(EMFloorPlan.Room.init),
            tables: snapshot.tables.map(EMFloorPlan.FloorTable.init)
        )
    }
}

extension FloorPlanDataFailure {
    init(_ failure: EMCoreError) {
        switch failure {
        case .connectivity:
            self = .unavailable
        case .cancelled:
            self = .cancelled
        case .unauthenticated:
            self = .unauthenticated
        case .configuration:
            self = .invalidConfiguration
        case .backend(let detail):
            self = .backend(code: detail.diagnosticCode)
        case .forbidden, .validation, .notFound, .conflict, .invalidResponse:
            self = .backend(code: nil)
        }
    }
}

extension EMFloorPlan.Room {
    init(_ value: EMCoreDomain.Room) {
        self.init(
            id: value.id,
            name: value.name,
            sort: value.sort,
            coverChargeCents: value.coverChargeCents,
            isCounter: value.isCounter
        )
    }
}

extension EMFloorPlan.FloorTable {
    init(_ value: EMCoreDomain.TableStatus) {
        self.init(
            tableId: value.tableId,
            roomId: value.roomId,
            name: value.name,
            seats: value.seats,
            posX: value.posX,
            posY: value.posY,
            shape: value.shape,
            orderId: value.orderId,
            covers: value.covers,
            openedAt: value.openedAt,
            occupied: value.occupied,
            reservedAt: value.reservedAt,
            reservedName: value.reservedName,
            readyCount: value.readyCount,
            isCounter: value.isCounter,
            billRequestedAt: value.billRequestedAt,
            cleaningSince: value.cleaningSince
        )
    }
}

