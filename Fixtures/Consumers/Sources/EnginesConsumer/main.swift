import EMCheckout
import EMEssentials
import EMFloorPlan
import EMInventory
import EMKitchenDisplay
import EMLoyalty
import EMMoney
import EMOrderTaking
import EMReservations
import Foundation

let room = Room(id: UUID(), name: "Dining room", sort: 0)
let agenda = ReservationAgenda(reservations: [], tables: [])
let inventory = InventoryOverview(
    stock: [],
    shoppingList: [],
    expiringLots: [],
    productCosts: [
        ProductCost(
            productId: UUID(),
            name: "Coffee",
            giacenza: 2,
            valoreCents: 1_000,
            costoUnitarioCents: 500
        )
    ],
    dishCosts: [
        DishCost(
            menuItemId: UUID(),
            name: "Espresso",
            priceCents: 150,
            ingredienti: 1,
            ingredientiConPrezzo: 1,
            costoCents: 25
        )
    ]
)
let ticket = OrderPrintTicket(title: "TABLE 1", lines: [])
let priceOverride = PriceListItem(
    priceListId: UUID(), menuItemId: UUID(), priceCents: 1_250
)
let payment = CheckoutFiscalReceipt.Payment(
    method: .contanti,
    amount: Money(cents: 1_250)
)

print(
    room.name,
    agenda.reservations.count,
    inventory.stock.count,
    ticket.title,
    priceOverride.priceCents,
    payment.amount.cents
)
