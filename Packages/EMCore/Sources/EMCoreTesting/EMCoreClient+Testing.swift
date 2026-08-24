public import EMCore
public import EMCoreDomain
internal import Foundation

/// Un client EMCore che risponde con ciò che gli si scrive.
///
/// Esiste perché fino a ieri un pacchetto che consuma EMCore poteva provare i
/// propri adapter **solo sul fallimento**: `EMCoreClient.unavailable` dice di no
/// a tutto, e le facade non si possono costruire da fuori. Le letture coerenti —
/// il catalogo, il conto, le due panoramiche, l'agenda — restavano verificabili
/// solo contro un server vero.
///
/// È un prodotto separato, come `EMHardwareKitTesting`, `EMFiscalITTesting` e
/// `EMCheckoutTesting`: chi lo vuole lo linka, e la libreria che si pubblica non
/// se lo porta dietro.
public struct EMCoreScript: Sendable {
    public var orderingCatalog: OrderingCatalog?
    public var bill: OrderBill?
    public var agenda: ReservationAgenda?
    public var inventoryOverview: InventoryOverview?
    public var loyaltyOverview: LoyaltyOverview?
    public var floorSnapshot: TableSnapshot?

    public init(
        orderingCatalog: OrderingCatalog? = nil,
        bill: OrderBill? = nil,
        agenda: ReservationAgenda? = nil,
        inventoryOverview: InventoryOverview? = nil,
        loyaltyOverview: LoyaltyOverview? = nil,
        floorSnapshot: TableSnapshot? = nil
    ) {
        self.orderingCatalog = orderingCatalog
        self.bill = bill
        self.agenda = agenda
        self.inventoryOverview = inventoryOverview
        self.loyaltyOverview = loyaltyOverview
        self.floorSnapshot = floorSnapshot
    }
}

public extension EMCoreClient {
    /// Un client che risponde con quanto scritto, e non raggiunge il resto.
    ///
    /// Ciò che non è stato scritto fallisce come ``EMCoreClient/unavailable``:
    /// è lo stesso backend, con qualcosa dentro.
    static func scripted(_ script: EMCoreScript) -> EMCoreClient {
        EMCoreClient(backend: ScriptedBackend(
            orderingCatalog: script.orderingCatalog,
            bill: script.bill,
            agenda: script.agenda,
            inventoryOverview: script.inventoryOverview,
            loyaltyOverview: script.loyaltyOverview,
            floorSnapshot: script.floorSnapshot
        ))
    }
}
