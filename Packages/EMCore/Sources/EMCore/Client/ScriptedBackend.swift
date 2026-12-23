package import EMCoreDomain
package import Foundation

/// Un backend che risponde solo con ciò che gli è stato scritto.
///
/// È l'unico doppio del pacchetto. Ce n'erano due — uno pubblico che falliva
/// sempre, uno interno ai test che sapeva anche riuscire — sulle stesse dodici
/// interfacce: il secondo era un sovrainsieme del primo, perché un backend
/// senza niente scritto **è** quello che non raggiunge niente.
///
/// L'accesso è `package`: i test del pacchetto e il prodotto `EMCoreTesting` lo
/// vedono, l'interfaccia pubblica no.
package struct ScriptedBackend: Sendable {
    package var orderingCatalog: OrderingCatalog?
    package var bill: OrderBill?
    package var agenda: ReservationAgenda?
    package var inventoryOverview: InventoryOverview?
    package var recipeSheet: RecipeSheet?
    package var loyaltyOverview: LoyaltyOverview?
    package var floorSnapshot: TableSnapshot?
    package var dayReport: DayReport?
    package var period: [PeriodDay]?

    package init(
        orderingCatalog: OrderingCatalog? = nil,
        bill: OrderBill? = nil,
        agenda: ReservationAgenda? = nil,
        inventoryOverview: InventoryOverview? = nil,
        recipeSheet: RecipeSheet? = nil,
        loyaltyOverview: LoyaltyOverview? = nil,
        floorSnapshot: TableSnapshot? = nil,
        dayReport: DayReport? = nil,
        period: [PeriodDay]? = nil
    ) {
        self.orderingCatalog = orderingCatalog
        self.bill = bill
        self.agenda = agenda
        self.inventoryOverview = inventoryOverview
        self.recipeSheet = recipeSheet
        self.loyaltyOverview = loyaltyOverview
        self.floorSnapshot = floorSnapshot
        self.dayReport = dayReport
        self.period = period
    }

    /// Ciò che non è stato scritto non si raggiunge, e la disposizione è
    /// `notSent`: nessuna mutazione è partita, quindi non c'è niente da
    /// riconciliare.
    package static var failure: EMCoreError {
        .connectivity(ConnectivityFailure(disposition: .notSent, diagnosticCode: "unavailable"))
    }

    package func scripted<Value: Sendable>(_ value: Value?) throws(EMCoreError) -> Value {
        guard let value else { throw Self.failure }
        return value
    }
}

extension ScriptedBackend: CheckoutLedgerBackend {
    package func payments(orderId: UUID) async throws(EMCoreError) -> [Payment] { throw Self.failure }
    package func recordPayment( orderId: UUID, method: PaymentMethodDB, amountCents: Int, posReference: String?, fiscalDocument: String?, staffId: UUID?, customerId: UUID? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func stampFiscalDocument(orderId: UUID, document: String) async throws(EMCoreError) { throw Self.failure }
    package func suspendOrder(orderId: UUID, customerId: UUID) async throws(EMCoreError) { throw Self.failure }
    package func applyDiscount( orderId: UUID, discountCents: Int, staffId: UUID?, reason: String? ) async throws(EMCoreError) { throw Self.failure }
    package func recordTip(orderId: UUID, amountCents: Int, staffId: UUID?) async throws(EMCoreError) { throw Self.failure }
    package func recordFiscalDocument( kind: FiscalDocumentKind, orderId: UUID?, parentDocumentId: UUID?, docNumber: String?, totalCents: Int, transmissionStatus: TransmissionStatus, transmissionDetail: String?, rawResponse: String?, staffId: UUID?, vatBreakdown: [VATAmount]?, refundMethod: RefundMethod?, refundedItems: [RefundedItem]? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func fiscalDocuments(orderId: UUID) async throws(EMCoreError) -> [FiscalDocument] { throw Self.failure }
    package func fiscalDocuments(from: Date, to: Date) async throws(EMCoreError) -> [FiscalDocument] { throw Self.failure }
    package func recordFiscalClosing( id: UUID, secondsAgo: Int, fromPanel: Bool ) async throws(EMCoreError) -> Int { throw Self.failure }
    package func latestFiscalClosings(limit: Int) async throws(EMCoreError) -> [FiscalClosing] { throw Self.failure }
    package func setTransmissionStatus( closingId: UUID, status: TransmissionStatus, detail: String?, raw: String? ) async throws(EMCoreError) -> Int { throw Self.failure }
    package func openPosAttempt(orderId: UUID) async throws(EMCoreError) -> PosAttempt? { throw Self.failure }
    package func beginPosAttempt( id: UUID, orderId: UUID, amountCents: Int, terminal: String, staffId: UUID? ) async throws(EMCoreError) { throw Self.failure }
    package func closePosAttempt( id: UUID, status: PosAttemptStatus, reference: String?, detail: String?, staffId: UUID?, customerId: UUID? ) async throws(EMCoreError) -> UUID? { throw Self.failure }
    package func documentsToRegularize() async throws(EMCoreError) -> [FiscalDocument] { throw Self.failure }
    package func regularize(documentId: UUID, reference: String) async throws(EMCoreError) { throw Self.failure }
    package func unfiscalizedOrders(from: Date, to: Date) async throws(EMCoreError) -> [UnfiscalizedOrder] { throw Self.failure }
}

extension ScriptedBackend: DevicesBackend {
    package func devices() async throws(EMCoreError) -> [DeviceConfiguration] { throw Self.failure }
    package func save(_ device: DeviceConfiguration) async throws(EMCoreError) { throw Self.failure }
    package func delete(id: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension ScriptedBackend: OnlinePaymentsBackend {
    package func start(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment { throw Self.failure }
    package func latest(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment? { throw Self.failure }
    package func cancel(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment? { throw Self.failure }
    package func problem(deviceID: UUID) async throws(EMCoreError) -> String? { throw Self.failure }
    package func readers(provider: String) async throws(EMCoreError) -> [OnlineReader] { throw Self.failure }
    package func pair(provider: String, code: String, name: String) async throws(EMCoreError) -> OnlineReader? { throw Self.failure }
}

extension ScriptedBackend: IntegrationsBackend {
    package func recentEvents(limit: Int) async throws(EMCoreError) -> [IntegrationEvent] { throw Self.failure }
    package func itemsToMap() async throws(EMCoreError) -> [ExternalItemToMap] { throw Self.failure }
    package func mapItem(source: String, externalRef: String, menuItemId: UUID) async throws(EMCoreError) { throw Self.failure }
    package func retry(eventId: UUID) async throws(EMCoreError) -> RetryOutcome { throw Self.failure }
}

extension ScriptedBackend: InventoryBackend {
    package func overview() async throws(EMCoreError) -> InventoryOverview { try scripted(inventoryOverview) }
    package func productBy(barcode: String) async throws(EMCoreError) -> ProductStock? { throw Self.failure }
    package func createProduct( barcode: String?, name: String, unit: String, minStock: Double ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func recordMovement( productId: UUID, quantity: Double, lot: String?, expiry: Date?, kind: MovementKind, staffId: UUID?, unitCostCents: Int? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func recipeSheet(menuItemId: UUID) async throws(EMCoreError) -> RecipeSheet { try scripted(recipeSheet) }
    package func saveRecipeItem( menuItemId: UUID, productId: UUID, quantity: Double ) async throws(EMCoreError) { throw Self.failure }
    package func deleteRecipeItem(id: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension ScriptedBackend: KitchenBackend {
    package func lineUpdates( department: String ) -> AsyncStream<ResourceUpdate<[KitchenLine], EMCoreError>> {
        AsyncStream { continuation in
            continuation.yield(.stale(nil, Self.failure))
            continuation.finish()
        }
    }
    package func activeLines(department: String) async throws(EMCoreError) -> [KitchenLine] { throw Self.failure }
    package func advance(_ lineID: UUID, to status: OrderLineStatus) async throws(EMCoreError) { throw Self.failure }
    package func revert(
        _ lineID: UUID, from current: OrderLineStatus, to previous: OrderLineStatus
    ) async throws(EMCoreError) -> Bool { throw Self.failure }
}

extension ScriptedBackend: LoyaltyBackend {
    package func overview() async throws(EMCoreError) -> LoyaltyOverview { try scripted(loyaltyOverview) }
    package func byCard(_ code: String) async throws(EMCoreError) -> CustomerPoints? { throw Self.failure }
    package func byId(_ id: UUID) async throws(EMCoreError) -> CustomerPoints? { throw Self.failure }
    package func saveSettings(centsPerPoint: Int, pointValueCents: Int) async throws(EMCoreError) { throw Self.failure }
    package func settings() async throws(EMCoreError) -> LoyaltySettings { throw Self.failure }
    package func createCustomer( name: String, contact: String?, cardCode: String? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func redeem(customerId: UUID, points: Int) async throws(EMCoreError) -> Int { throw Self.failure }
    package func redeemAsPayment( customerId: UUID, orderId: UUID, points: Int, staffId: UUID? ) async throws(EMCoreError) -> Int { throw Self.failure }
    package func openBalances() async throws(EMCoreError) -> [CustomerOpenBalance] { throw Self.failure }
    package func exportCustomer(id: UUID) async throws(EMCoreError) -> String { throw Self.failure }
    package func eraseCustomer(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func card(customerId: UUID) async throws(EMCoreError) -> CustomerCard? { throw Self.failure }
    package func saveProfile( customerId: UUID, note: String, tags: [String], allergies: String, consent: Bool ) async throws(EMCoreError) { throw Self.failure }
    package func suspendedOrders(customerId: UUID) async throws(EMCoreError) -> [Order] { throw Self.failure }
}

extension ScriptedBackend: MenuCatalogBackend {
    package func orderingCatalog() async throws(EMCoreError) -> OrderingCatalog { try scripted(orderingCatalog) }
    package func categories() async throws(EMCoreError) -> [MenuCategory] { throw Self.failure }
    package func items() async throws(EMCoreError) -> [MenuItem] { throw Self.failure }
    package func setSoldOut(itemId: UUID, _ flag: Bool) async throws(EMCoreError) { throw Self.failure }
    package func save(_ input: MenuItemInput) async throws(EMCoreError) -> MenuItem { throw Self.failure }
    package func delete(itemId: UUID) async throws(EMCoreError) { throw Self.failure }
    package func saveCategory(_ category: MenuCategory) async throws(EMCoreError) -> MenuCategory { throw Self.failure }
    package func deleteCategory(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func setCoverCharge(roomId: UUID, cents: Int) async throws(EMCoreError) { throw Self.failure }
    package func setCounterRoom(roomId: UUID, isCounter: Bool) async throws(EMCoreError) { throw Self.failure }
    package func saveComboGroup(_ group: ComboGroup) async throws(EMCoreError) -> ComboGroup { throw Self.failure }
    package func deleteComboGroup(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func saveComboOption(_ option: ComboOption) async throws(EMCoreError) -> ComboOption { throw Self.failure }
    package func deleteComboOption(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func resolvePriceList(channel: OrderChannel) async throws(EMCoreError) -> UUID? { throw Self.failure }
    package func priceOverrides(listId: UUID) async throws(EMCoreError) -> [UUID: Int] { throw Self.failure }
    package func savePriceList(_ list: PriceList) async throws(EMCoreError) -> PriceList { throw Self.failure }
    package func deletePriceList(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func setListPrice(listId: UUID, itemId: UUID, cents: Int) async throws(EMCoreError) { throw Self.failure }
    package func removeListPrice(listId: UUID, itemId: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension ScriptedBackend: OrdersBackend {
    package func openOrder( tableId: UUID, covers: Int, waiterId: UUID? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func submitOrder( submissionId: UUID, tableId: UUID, covers: Int, waiterId: UUID?, lines: [NewOrderLine] ) async throws(EMCoreError) -> [OrderLine] { throw Self.failure }
    package func order(id: UUID) async throws(EMCoreError) -> Order { throw Self.failure }
    package func lines(orderId: UUID) async throws(EMCoreError) -> [OrderLine] { throw Self.failure }
    package func bill(orderID: UUID) async throws(EMCoreError) -> OrderBill { try scripted(bill) }
    package func todayRevenueCents(timeZone: String) async throws(EMCoreError) -> Int { throw Self.failure }
    package func cancelOrder(_ orderId: UUID) async throws(EMCoreError) { throw Self.failure }
    package func voidLine(
        _ lineId: UUID, quantity: Int, reason: String
    ) async throws(EMCoreError) { throw Self.failure }
    package func moveOrder(
        _ orderId: UUID, toTable tableId: UUID, merging: Bool
    ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func setPriceList( orderId: UUID, priceListId: UUID?, staffId: UUID? ) async throws(EMCoreError) { throw Self.failure }
    package func setChannel(orderId: UUID, channel: OrderChannel) async throws(EMCoreError) -> UUID? { throw Self.failure }
    package func requestBill(orderId: UUID) async throws(EMCoreError) -> Date { throw Self.failure }
    package func fireCourse(orderId: UUID, course: Int) async throws(EMCoreError) -> [OrderLine] { throw Self.failure }
}

extension ScriptedBackend: ReservationsBackend {
    package func day(_ date: Date) async throws(EMCoreError) -> [Reservation] { throw Self.failure }
    package func agenda(day: Date) async throws(EMCoreError) -> ReservationAgenda { try scripted(agenda) }
    package func save( id: UUID?, customerName: String, phone: String?, startsAt: Date, endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID? ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func setStatus(_ id: UUID, _ status: ReservationStatus) async throws(EMCoreError) { throw Self.failure }
    package func seat(_ id: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func capacity() async throws(EMCoreError) -> Int? { throw Self.failure }
    package func setCapacity(_ maxCovers: Int?) async throws(EMCoreError) { throw Self.failure }
    package func stays() async throws(EMCoreError) -> [StayEstimate] { throw Self.failure }
    package func setStay(minCovers: Int, minutes: Int?) async throws(EMCoreError) { throw Self.failure }
    package func waitlist() async throws(EMCoreError) -> [WaitlistEntry] { throw Self.failure }
    package func joinWaitlist( id: UUID, name: String, covers: Int, phone: String?, note: String? ) async throws(EMCoreError) { throw Self.failure }
    package func leaveWaitlist(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func seatWaitlist(id: UUID, tableId: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func serviceSheet(from: Date, to: Date) async throws(EMCoreError) -> [ServiceSheetRow] { throw Self.failure }
    package func guests(orderId: UUID) async throws(EMCoreError) -> [SeatedGuest] { throw Self.failure }
}

extension ScriptedBackend: StationSessionBackend {
    package func restore() async throws(EMCoreError) -> Station { throw Self.failure }
    package func configure(_ credentials: StationCredentials) async throws(EMCoreError) -> Station { throw Self.failure }
    package func verifyPIN(staffID: UUID, pin: String) async throws(EMCoreError) -> Bool { throw Self.failure }
    package func endShift() async throws(EMCoreError) { throw Self.failure }
    package func minimumAppVersion() async throws(EMCoreError) -> AppVersion { throw Self.failure }
    package func updateFeedback( soundEnabled: Bool, hapticsEnabled: Bool, volume: Int ) async throws(EMCoreError) { throw Self.failure }
}

extension ScriptedBackend: TablesBackend {
    package func rooms() async throws(EMCoreError) -> [Room] { throw Self.failure }
    package func tableStatus() async throws(EMCoreError) -> [TableStatus] { throw Self.failure }
    package func floorUpdates() -> AsyncStream<ResourceUpdate<TableSnapshot, EMCoreError>> {
        let snapshot = floorSnapshot
        return AsyncStream { continuation in
            if let snapshot {
                continuation.yield(.current(snapshot))
            } else {
                continuation.yield(.stale(nil, Self.failure))
            }
            continuation.finish()
        }
    }
    package func saveRoom(id: UUID, name: String, sort: Int) async throws(EMCoreError) { throw Self.failure }
    package func deleteRoom(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func saveTable( id: UUID, roomId: UUID, name: String, seats: Int, posX: Double, posY: Double, shape: String ) async throws(EMCoreError) { throw Self.failure }
    package func deleteTable(id: UUID) async throws(EMCoreError) { throw Self.failure }
    package func markClean(tableId: UUID) async throws(EMCoreError) { throw Self.failure }
}

extension ScriptedBackend: WorkforceBackend {
    package func allStaff() async throws(EMCoreError) -> [Staff] { throw Self.failure }
    package func createStaff( name: String, pin: String, permissions: [String] ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func setPin(staffId: UUID, pin: String) async throws(EMCoreError) { throw Self.failure }
    package func updateStaff( id: UUID, name: String, permissions: [String], active: Bool ) async throws(EMCoreError) { throw Self.failure }
    package func actionLog(from: Date, to: Date) async throws(EMCoreError) -> [ActionLogEntry] { throw Self.failure }
}

extension ScriptedBackend: ReportsBackend {
    package func day(_ day: Date?) async throws(EMCoreError) -> DayReport { try scripted(dayReport) }
    package func period(from: Date, through: Date) async throws(EMCoreError) -> [PeriodDay] { try scripted(period) }
    package func vat(from: Date, through: Date) async throws(EMCoreError) -> [VATDay] { throw Self.failure }
}

extension ScriptedBackend: CashRegisterBackend {
    package func openSession() async throws(EMCoreError) -> CashSession? { throw Self.failure }
    package func recentSessions(limit: Int) async throws(EMCoreError) -> [CashSession] { throw Self.failure }
    package func movements(sessionId: UUID) async throws(EMCoreError) -> [CashMovement] { throw Self.failure }
    package func totals() async throws(EMCoreError) -> CashSessionTotals? { throw Self.failure }
    package func open(floatCents: Int) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func recordMovement( kind: CashMovement.Kind, amountCents: Int, reason: String ) async throws(EMCoreError) -> UUID { throw Self.failure }
    package func close(sessionId: UUID, count: CashCount) async throws(EMCoreError) -> CashSessionTotals { throw Self.failure }
    package func logDrawerOpening(reason: String?) async throws(EMCoreError) { throw Self.failure }
}

extension ScriptedBackend: VenueBackend {
    package func settings() async throws(EMCoreError) -> VenueSettings { throw Self.failure }
    package func save(_ settings: VenueSettings) async throws(EMCoreError) { throw Self.failure }
}
