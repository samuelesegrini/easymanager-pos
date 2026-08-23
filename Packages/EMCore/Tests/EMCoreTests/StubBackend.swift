import Foundation
import Testing
@testable import EMCore

/// Un backend scriptabile che conforma a ogni interfaccia interna di EMCore.
///
/// Esiste perché le facade pubbliche parlano con un backend interno, e senza un
/// adapter scritto a mano quella seam si può provare solo sul fallimento. Ogni
/// operazione fallisce come ``EMCoreClient/unavailable``, tranne le letture
/// coerenti a cui si è dato un valore: sono quelle che hanno logica da provare.
struct StubBackend: Sendable {
    var orderingCatalogValue: OrderingCatalog?
    var billValue: OrderBill?
    var agendaValue: ReservationAgenda?
    var inventoryOverviewValue: InventoryOverview?
    var loyaltyOverviewValue: LoyaltyOverview?
    var floorSnapshotValue: TableSnapshot?

    static var failure: EMCoreError {
        .connectivity(ConnectivityFailure(disposition: .notSent, diagnosticCode: "stub"))
    }

    func scripted<Value: Sendable>(_ value: Value?) throws(EMCoreError) -> Value {
        guard let value else { throw Self.failure }
        return value
    }
}

extension StubBackend: CheckoutLedgerBackend {
    func payments(orderId: UUID) async throws(EMCoreError) -> [Payment] { throw Self.failure }
    func recordPayment( orderId: UUID, method: PaymentMethodDB, amountCents: Int, posReference: String?, fiscalDocument: String?, staffId: UUID?, customerId: UUID? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func stampFiscalDocument(orderId: UUID, document: String) async throws(EMCoreError) { throw Self.failure }
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(EMCoreError) { throw Self.failure }
    func applyDiscount( orderId: UUID, discountCents: Int, staffId: UUID?, reason: String? ) async throws(EMCoreError) { throw Self.failure }
    func recordTip(orderId: UUID, amountCents: Int, staffId: UUID?) async throws(EMCoreError) { throw Self.failure }
    func recordFiscalDocument( kind: FiscalDocumentKind, orderId: UUID?, parentDocumentId: UUID?, docNumber: String?, totalCents: Int, transmissionStatus: TransmissionStatus, transmissionDetail: String?, rawResponse: String?, staffId: UUID? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func fiscalDocuments(orderId: UUID) async throws(EMCoreError) -> [FiscalDocument] { throw Self.failure }
    func fiscalDocuments(from: Date, to: Date) async throws(EMCoreError) -> [FiscalDocument] { throw Self.failure }
    func setTransmissionStatus( date: Date, status: TransmissionStatus, detail: String?, raw: String? ) async throws(EMCoreError) -> Int { throw Self.failure }
}

extension StubBackend: DevicesBackend {
    func devices() async throws(EMCoreError) -> [DeviceConfiguration] { throw Self.failure }
    func allDevices() async throws(EMCoreError) -> [DeviceConfiguration] { throw Self.failure }
    func save(_ device: DeviceConfiguration) async throws(EMCoreError) { throw Self.failure }
    func delete(id: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension StubBackend: IntegrationsBackend {
    func recentEvents(limit: Int) async throws(EMCoreError) -> [IntegrationEvent] { throw Self.failure }
}

extension StubBackend: InventoryBackend {
    func overview() async throws(EMCoreError) -> InventoryOverview { try scripted(inventoryOverviewValue) }
    func productBy(barcode: String) async throws(EMCoreError) -> ProductStock? { throw Self.failure }
    func createProduct( barcode: String?, name: String, unit: String, minStock: Double ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func recordMovement( productId: UUID, quantity: Double, lot: String?, expiry: Date?, kind: MovementKind, staffId: UUID?, unitCostCents: Int? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func dishCosts() async throws(EMCoreError) -> [DishCost] { throw Self.failure }
    func recipe(menuItemId: UUID) async throws(EMCoreError) -> [RecipeItem] { throw Self.failure }
    func saveRecipeItem( menuItemId: UUID, productId: UUID, quantity: Double ) async throws(EMCoreError) { throw Self.failure }
    func deleteRecipeItem(id: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension StubBackend: KitchenBackend {
    func lineUpdates(
        department: String
    ) -> AsyncStream<ResourceUpdate<[KitchenLine], EMCoreError>> {
        AsyncStream { continuation in
            continuation.yield(.stale(nil, Self.failure))
            continuation.finish()
        }
    }
    func activeLines(department: String) async throws(EMCoreError) -> [KitchenLine] { throw Self.failure }
    func advance(_ lineID: UUID, to status: OrderLineStatus) async throws(EMCoreError) { throw Self.failure }
}

extension StubBackend: LoyaltyBackend {
    func overview() async throws(EMCoreError) -> LoyaltyOverview { try scripted(loyaltyOverviewValue) }
    func byCard(_ code: String) async throws(EMCoreError) -> CustomerPoints? { throw Self.failure }
    func byId(_ id: UUID) async throws(EMCoreError) -> CustomerPoints? { throw Self.failure }
    func saveSettings(centsPerPoint: Int, pointValueCents: Int) async throws(EMCoreError) { throw Self.failure }
    func settings() async throws(EMCoreError) -> LoyaltySettings { throw Self.failure }
    func createCustomer( name: String, contact: String?, cardCode: String? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func redeem(customerId: UUID, points: Int) async throws(EMCoreError) -> Int { throw Self.failure }
    func redeemAsPayment( customerId: UUID, orderId: UUID, points: Int, staffId: UUID? ) async throws(EMCoreError) -> Int { throw Self.failure }
    func openBalances() async throws(EMCoreError) -> [CustomerOpenBalance] { throw Self.failure }
    func suspendedOrders(customerId: UUID) async throws(EMCoreError) -> [Order] { throw Self.failure }
}

extension StubBackend: MenuCatalogBackend {
    func orderingCatalog() async throws(EMCoreError) -> OrderingCatalog { try scripted(orderingCatalogValue) }
    func categories() async throws(EMCoreError) -> [MenuCategory] { throw Self.failure }
    func items() async throws(EMCoreError) -> [MenuItem] { throw Self.failure }
    func setSoldOut(itemId: UUID, _ flag: Bool) async throws(EMCoreError) { throw Self.failure }
    func save(_ input: MenuItemInput) async throws(EMCoreError) -> MenuItem { throw Self.failure }
    func delete(itemId: UUID) async throws(EMCoreError) { throw Self.failure }
    func saveCategory(_ category: MenuCategory) async throws(EMCoreError) -> MenuCategory { throw Self.failure }
    func deleteCategory(id: UUID) async throws(EMCoreError) { throw Self.failure }
    func setCoverCharge(roomId: UUID, cents: Int) async throws(EMCoreError) { throw Self.failure }
    func setCounterRoom(roomId: UUID, isCounter: Bool) async throws(EMCoreError) { throw Self.failure }
    func saveComboGroup(_ group: ComboGroup) async throws(EMCoreError) -> ComboGroup { throw Self.failure }
    func deleteComboGroup(id: UUID) async throws(EMCoreError) { throw Self.failure }
    func saveComboOption(_ option: ComboOption) async throws(EMCoreError) -> ComboOption { throw Self.failure }
    func deleteComboOption(id: UUID) async throws(EMCoreError) { throw Self.failure }
    func resolvePriceList(channel: OrderChannel) async throws(EMCoreError) -> UUID? { throw Self.failure }
    func priceOverrides(listId: UUID) async throws(EMCoreError) -> [UUID: Int] { throw Self.failure }
    func savePriceList(_ list: PriceList) async throws(EMCoreError) -> PriceList { throw Self.failure }
    func deletePriceList(id: UUID) async throws(EMCoreError) { throw Self.failure }
    func setListPrice(listId: UUID, itemId: UUID, cents: Int) async throws(EMCoreError) { throw Self.failure }
    func removeListPrice(listId: UUID, itemId: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension StubBackend: OrdersBackend {
    func openOrder( tableId: UUID, covers: Int, waiterId: UUID? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func submitOrder( submissionId: UUID, tableId: UUID, covers: Int, waiterId: UUID?, lines: [NewOrderLine] ) async throws(EMCoreError) -> [OrderLine] { throw Self.failure }
    func order(id: UUID) async throws(EMCoreError) -> Order { throw Self.failure }
    func lines(orderId: UUID) async throws(EMCoreError) -> [OrderLine] { throw Self.failure }
    func bill(orderID: UUID) async throws(EMCoreError) -> OrderBill { try scripted(billValue) }
    func closeOrder(_ orderId: UUID) async throws(EMCoreError) { throw Self.failure }
    func todayRevenueCents(timeZone: String) async throws(EMCoreError) -> Int { throw Self.failure }
    func cancelOrder(_ orderId: UUID) async throws(EMCoreError) { throw Self.failure }
    func setPriceList( orderId: UUID, priceListId: UUID?, staffId: UUID? ) async throws(EMCoreError) { throw Self.failure }
}

extension StubBackend: ReservationsBackend {
    func day(_ date: Date) async throws(EMCoreError) -> [Reservation] { throw Self.failure }
    func agenda(day: Date) async throws(EMCoreError) -> ReservationAgenda { try scripted(agendaValue) }
    func save( id: UUID?, customerName: String, phone: String?, startsAt: Date, endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func setStatus(_ id: UUID, _ status: ReservationStatus) async throws(EMCoreError) { throw Self.failure }
    func seat(_ id: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID { throw Self.failure }
}

extension StubBackend: StationSessionBackend {
    func restore() async throws(EMCoreError) -> Station { throw Self.failure }
    func configure(_ credentials: StationCredentials) async throws(EMCoreError) -> Station { throw Self.failure }
    func verifyPIN(staffID: UUID, pin: String) async throws(EMCoreError) -> Bool { throw Self.failure }
    func updateFeedback( soundEnabled: Bool, hapticsEnabled: Bool, volume: Int ) async throws(EMCoreError) { throw Self.failure }
}

extension StubBackend: TablesBackend {
    func rooms() async throws(EMCoreError) -> [Room] { throw Self.failure }
    func tableStatus() async throws(EMCoreError) -> [TableStatus] { throw Self.failure }
    func floorUpdates() -> AsyncStream<ResourceUpdate<TableSnapshot, EMCoreError>> {
        let snapshot = floorSnapshotValue
        return AsyncStream { continuation in
            if let snapshot {
                continuation.yield(.current(snapshot))
            } else {
                continuation.yield(.stale(nil, Self.failure))
            }
            continuation.finish()
        }
    }
    func saveRoom(id: UUID, name: String, sort: Int) async throws(EMCoreError) { throw Self.failure }
    func deleteRoom(id: UUID) async throws(EMCoreError) { throw Self.failure }
    func saveTable( id: UUID, roomId: UUID, name: String, seats: Int, posX: Double, posY: Double, shape: String ) async throws(EMCoreError) { throw Self.failure }
    func deleteTable(id: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension StubBackend: WorkforceBackend {
    func allStaff() async throws(EMCoreError) -> [Staff] { throw Self.failure }
    func createStaff( name: String, pin: String, permissions: [String] ) async throws(EMCoreError) -> UUID { throw Self.failure }
    func setPin(staffId: UUID, pin: String) async throws(EMCoreError) { throw Self.failure }
    func updateStaff( id: UUID, name: String, permissions: [String], active: Bool ) async throws(EMCoreError) { throw Self.failure }
    func activeStaff() async throws(EMCoreError) -> [Staff] { throw Self.failure }
}
