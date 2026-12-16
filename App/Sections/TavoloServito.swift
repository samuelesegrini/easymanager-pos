import Foundation
import EMCoreDomain
import EMFloorPlan

/// Il tavolo che la sala sta servendo, da qualunque schermata arrivi.
///
/// La mappa della sala parla il vocabolario del suo pacchetto (`FloorTable`),
/// i conti e il banco quello di EMCore (`TableStatus`). Alla presa comanda
/// servono quattro cose sole, e sono le stesse in tutti e due.
struct TavoloServito: Sendable, Hashable, Identifiable {
    let tableId: UUID
    let name: String
    /// L'ordine aperto sul tavolo, se c'è: porta con sé listino e coperti.
    let orderId: UUID?
    /// I coperti già congelati sull'ordine; `nil` su un tavolo libero.
    let covers: Int?

    var id: UUID { tableId }
}

extension TavoloServito {
    init(_ table: EMCoreDomain.TableStatus) {
        self.init(tableId: table.tableId, name: table.name, orderId: table.orderId, covers: table.covers)
    }

    init(_ table: EMFloorPlan.FloorTable) {
        self.init(tableId: table.tableId, name: table.name, orderId: table.orderId, covers: table.covers)
    }
}
