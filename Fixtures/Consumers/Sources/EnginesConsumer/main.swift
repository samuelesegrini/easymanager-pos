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
    stock: [], shoppingList: [], expiringLots: [], productCosts: [], dishCosts: []
)
let ticket = OrderPrintTicket(title: "TABLE 1", lines: [])
let payment = CheckoutFiscalReceipt.Payment(
    method: .contanti,
    amount: Money(cents: 1_250)
)

print(room.name, agenda.reservations.count, inventory.stock.count, ticket.title, payment.amount.cents)
