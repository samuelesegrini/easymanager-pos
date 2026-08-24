import Testing
import EMMoney
import EMFloorPlan
import EMInventory
import EMKitchenDisplay
import EMLoyalty
import EMOrderTaking
import EMReservations

@Test("Public feature products compose without the app or backend")
func publicFeatureProductsCompose() {
    let money = Money(cents: 1_250)
    let floor = FloorPlanSnapshot(rooms: [], tables: [])
    let inventory = InventoryOverview(
        stock: [],
        shoppingList: [],
        expiringLots: [],
        productCosts: [],
        dishCosts: []
    )
    let kitchen = KitchenSnapshot(lines: [])
    let loyalty = LoyaltyOverview(customers: [], openBalances: [], settings: .standard)
    let catalog = OrderCatalogSnapshot(menuItems: [], departments: [], priceLists: [])
    let agenda = ReservationAgenda(reservations: [], tables: [])

    #expect(money.cents == 1_250)
    #expect(floor.tables.isEmpty)
    #expect(inventory.stock.isEmpty)
    #expect(kitchen.lines.isEmpty)
    #expect(loyalty.customers.isEmpty)
    #expect(catalog.menuItems.isEmpty)
    #expect(agenda.reservations.isEmpty)
}
