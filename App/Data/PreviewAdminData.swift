#if DEBUG
import Foundation
import EMCore
import EMCoreDomain

/// Adapter deterministici per le superfici che l'app possiede.
///
/// Prima esisteva solo «tutto non disponibile»: onesto, ma significava che lo
/// stato pieno di ventiquattro schermate non lo vedeva mai nessuno — né una
/// preview né un test. Questi rispondono con le fixture di EMCore, senza rete e
/// senza configurazione.
///
/// Ognuno accetta un `failure`: una schermata si giudica anche da come dice che
/// qualcosa non è andato, e quello stato va potuto disegnare.
struct PreviewMenuAdminData: MenuAdminData {
    var catalogValue = MenuAdminCatalog(
        categories: MenuCategory.previewList,
        items: MenuItem.previewList,
        priceLists: [],
        comboGroups: [],
        comboOptions: []
    )
    var failure: AdminDataFailure?

    private func guardFailure() throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func catalog() async throws(AdminDataFailure) -> MenuAdminCatalog {
        try guardFailure()
        return catalogValue
    }

    func listPrices(listID: UUID) async throws(AdminDataFailure) -> [UUID: Int] {
        try guardFailure()
        return [:]
    }

    func save(_ input: MenuItemInput) async throws(AdminDataFailure) -> MenuItem {
        try guardFailure()
        return catalogValue.items.first ?? MenuItem.previewList[0]
    }

    func deleteItem(id: UUID) async throws(AdminDataFailure) { try guardFailure() }
    func setSoldOut(itemID: UUID, _ flag: Bool) async throws(AdminDataFailure) { try guardFailure() }

    func saveCategory(_ category: MenuCategory) async throws(AdminDataFailure) -> MenuCategory {
        try guardFailure()
        return category
    }

    func deleteCategory(id: UUID) async throws(AdminDataFailure) { try guardFailure() }

    func savePriceList(_ list: PriceList) async throws(AdminDataFailure) -> PriceList {
        try guardFailure()
        return list
    }

    func deletePriceList(id: UUID) async throws(AdminDataFailure) { try guardFailure() }
    func setListPrice(listID: UUID, itemID: UUID, cents: Int) async throws(AdminDataFailure) { try guardFailure() }
    func removeListPrice(listID: UUID, itemID: UUID) async throws(AdminDataFailure) { try guardFailure() }

    func saveComboGroup(_ group: ComboGroup) async throws(AdminDataFailure) -> ComboGroup {
        try guardFailure()
        return group
    }

    func deleteComboGroup(id: UUID) async throws(AdminDataFailure) { try guardFailure() }

    func saveComboOption(_ option: ComboOption) async throws(AdminDataFailure) -> ComboOption {
        try guardFailure()
        return option
    }

    func deleteComboOption(id: UUID) async throws(AdminDataFailure) { try guardFailure() }
}

struct PreviewFloorAdminData: FloorAdminData {
    var layoutValue = FloorLayout(
        rooms: [.previewSala, .previewDehors],
        tables: TableStatus.previewMix
    )
    var failure: AdminDataFailure?

    private func guardFailure() throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func layout() async throws(AdminDataFailure) -> FloorLayout {
        try guardFailure()
        return layoutValue
    }

    func rooms() async throws(AdminDataFailure) -> [Room] {
        try guardFailure()
        return layoutValue.rooms
    }

    func openTables() async throws(AdminDataFailure) -> [TableStatus] {
        try guardFailure()
        return layoutValue.tables
    }

    func saveRoom(id: UUID, name: String, sort: Int) async throws(AdminDataFailure) { try guardFailure() }
    func deleteRoom(id: UUID) async throws(AdminDataFailure) { try guardFailure() }
    func saveTable(
        id: UUID, roomID: UUID, name: String, seats: Int,
        posX: Double, posY: Double, shape: String
    ) async throws(AdminDataFailure) { try guardFailure() }
    func deleteTable(id: UUID) async throws(AdminDataFailure) { try guardFailure() }
    func setCoverCharge(roomID: UUID, cents: Int) async throws(AdminDataFailure) { try guardFailure() }
    func setCounterRoom(roomID: UUID, isCounter: Bool) async throws(AdminDataFailure) { try guardFailure() }
}

struct PreviewHardwareAdminData: HardwareAdminData {
    var devices = DeviceConfiguration.previewList
    var failure: AdminDataFailure?

    func active() async throws(AdminDataFailure) -> [DeviceConfiguration] {
        if let failure { throw failure }
        return devices.filter(\.active)
    }

    func all() async throws(AdminDataFailure) -> [DeviceConfiguration] {
        if let failure { throw failure }
        return devices
    }

    func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) {
        if let failure { throw failure }
    }
}

struct PreviewWorkforceAdminData: WorkforceAdminData {
    var staff = Staff.previewList
    var failure: AdminDataFailure?

    func all() async throws(AdminDataFailure) -> [Staff] {
        if let failure { throw failure }
        return staff
    }

    func active() async throws(AdminDataFailure) -> [Staff] {
        if let failure { throw failure }
        return staff.filter(\.active)
    }

    func save(_ edit: StaffEdit) async throws(AdminDataFailure) {
        if let failure { throw failure }
    }
}

struct PreviewFiscalDocumentData: FiscalDocumentData {
    var documents: [FiscalDocument] = []
    var failure: AdminDataFailure?

    func documents(from: Date, to: Date) async throws(AdminDataFailure) -> [FiscalDocument] {
        if let failure { throw failure }
        return documents
    }

    func recordClosing(id: UUID, secondsAgo: Int, fromPanel: Bool) async throws(AdminDataFailure) -> Int {
        if let failure { throw failure }
        return documents.count
    }

    func latestClosings(limit: Int) async throws(AdminDataFailure) -> [FiscalClosing] {
        if let failure { throw failure }
        return []
    }

    func setTransmission(
        closingID: UUID, status: TransmissionStatus, detail: String?, raw: String?
    ) async throws(AdminDataFailure) -> Int {
        if let failure { throw failure }
        return documents.count
    }

    func record(
        kind: FiscalDocumentKind, orderID: UUID?, parentDocumentID: UUID?,
        docNumber: String?, totalCents: Int, transmissionStatus: TransmissionStatus,
        transmissionDetail: String?, rawResponse: String?, staffID: UUID?
    ) async throws(AdminDataFailure) -> UUID {
        if let failure { throw failure }
        return UUID()
    }
}

struct PreviewRegisterData: RegisterData {
    var revenueCents = 123_450
    var lines: [OrderLine] = []
    var suspended: [Order] = []
    var failure: AdminDataFailure?

    func todayRevenueCents() async throws(AdminDataFailure) -> Int {
        if let failure { throw failure }
        return revenueCents
    }

    func lines(orderID: UUID) async throws(AdminDataFailure) -> [OrderLine] {
        if let failure { throw failure }
        return lines
    }

    func cancelOrder(_ orderID: UUID) async throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func voidLine(_ lineID: UUID, quantity: Int, reason: String) async throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func moveOrder(
        _ orderID: UUID, toTable tableID: UUID, merging: Bool
    ) async throws(AdminDataFailure) -> UUID {
        if let failure { throw failure }
        return orderID
    }

    func fireCourse(orderID: UUID, course: Int) async throws(AdminDataFailure) -> [OrderLine] {
        if let failure { throw failure }
        return lines.filter { $0.held == true && $0.course <= course }
    }

    func suspendedOrders(customerID: UUID) async throws(AdminDataFailure) -> [Order] {
        if let failure { throw failure }
        return suspended
    }
}

struct PreviewRecipeData: RecipeData {
    var recipe = RecipeSheet(items: [], products: [], costs: [], dishCost: nil)
    var failure: AdminDataFailure?

    func sheet(menuItemID: UUID) async throws(AdminDataFailure) -> RecipeSheet {
        if let failure { throw failure }
        return recipe
    }

    func saveItem(
        menuItemID: UUID, productID: UUID, quantity: Double
    ) async throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func deleteItem(id: UUID) async throws(AdminDataFailure) {
        if let failure { throw failure }
    }
}

struct PreviewIntegrationLogData: IntegrationLogData {
    var events = IntegrationEvent.previewList
    var toMap = [ExternalItemToMap(source: "deliverect", externalRef: "SKU-9",
                                   externalName: "Pizza del giorno", eventi: 2, ultimo: Date())]
    var retryOutcome = RetryOutcome(ok: true, id: UUID(), error: nil)
    var failure: AdminDataFailure?

    func recent(limit: Int) async throws(AdminDataFailure) -> [IntegrationEvent] {
        if let failure { throw failure }
        return Array(events.prefix(limit))
    }

    func itemsToMap() async throws(AdminDataFailure) -> [ExternalItemToMap] {
        if let failure { throw failure }
        return toMap
    }

    func map(_ item: ExternalItemToMap, to menuItemID: UUID) async throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func retry(eventID: UUID) async throws(AdminDataFailure) -> RetryOutcome {
        if let failure { throw failure }
        return retryOutcome
    }
}
final class PreviewBookingRulesData: BookingRulesData, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: BookingRules
    let failure: AdminDataFailure?

    init(rules: BookingRules = .previewCena, failure: AdminDataFailure? = nil) {
        stored = rules
        self.failure = failure
    }

    func rules() async throws(AdminDataFailure) -> BookingRules {
        if let failure { throw failure }
        return lock.withLock { stored }
    }

    func save(_ rules: BookingRules) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock { stored = rules }
    }
}

extension BookingRules {
    /// Cena dal martedì alla domenica, pranzo nel fine settimana.
    static var previewCena: BookingRules {
        BookingRules(
            onlineEnabled: true, venueName: "Da Mario", venuePhone: "055 123456",
            hours: (2...7).map { Service(weekday: $0, firstSeating: "19:30", lastSeating: "21:30") }
                + [6, 7].map { Service(weekday: $0, firstSeating: "12:30", lastSeating: "14:00") },
            durations: [Stay(minCovers: 1, minutes: 90), Stay(minCovers: 5, minutes: 120)])
    }
}

final class PreviewReservationCapacityData: ReservationCapacityData, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Int?
    let failure: AdminDataFailure?

    init(maxCovers: Int? = 80, failure: AdminDataFailure? = nil) {
        stored = maxCovers
        self.failure = failure
    }

    func capacity() async throws(AdminDataFailure) -> Int? {
        if let failure { throw failure }
        return lock.withLock { stored }
    }

    func setCapacity(_ maxCovers: Int?) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock { stored = maxCovers }
    }
}

#endif
