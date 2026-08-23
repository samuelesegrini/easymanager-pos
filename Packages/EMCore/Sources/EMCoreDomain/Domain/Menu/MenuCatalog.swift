public import Foundation

/// The data needed to start an ordering flow from one coherent refresh.
public struct OrderingCatalog: Sendable, Equatable {
    public let categories: [MenuCategory]
    public let items: [MenuItem]
    public let priceLists: [PriceList]
    public let comboGroups: [ComboGroup]
    public let comboOptions: [ComboOption]
    public let devices: [DeviceConfiguration]

    public init(
        categories: [MenuCategory],
        items: [MenuItem],
        priceLists: [PriceList],
        comboGroups: [ComboGroup],
        comboOptions: [ComboOption],
        devices: [DeviceConfiguration]
    ) {
        self.categories = categories
        self.items = items
        self.priceLists = priceLists
        self.comboGroups = comboGroups
        self.comboOptions = comboOptions
        self.devices = devices
    }
}

package protocol MenuCatalogBackend: Sendable {
    func orderingCatalog() async throws(EMCoreError) -> OrderingCatalog
    func categories() async throws(EMCoreError) -> [MenuCategory]
    func items() async throws(EMCoreError) -> [MenuItem]
    func setSoldOut(itemId: UUID, _ flag: Bool) async throws(EMCoreError)
    func save(_ input: MenuItemInput) async throws(EMCoreError) -> MenuItem
    func delete(itemId: UUID) async throws(EMCoreError)
    func saveCategory(_ category: MenuCategory) async throws(EMCoreError) -> MenuCategory
    func deleteCategory(id: UUID) async throws(EMCoreError)
    func setCoverCharge(roomId: UUID, cents: Int) async throws(EMCoreError)
    func setCounterRoom(roomId: UUID, isCounter: Bool) async throws(EMCoreError)
    func saveComboGroup(_ group: ComboGroup) async throws(EMCoreError) -> ComboGroup
    func deleteComboGroup(id: UUID) async throws(EMCoreError)
    func saveComboOption(_ option: ComboOption) async throws(EMCoreError) -> ComboOption
    func deleteComboOption(id: UUID) async throws(EMCoreError)
    func resolvePriceList(channel: OrderChannel) async throws(EMCoreError) -> UUID?
    func priceOverrides(listId: UUID) async throws(EMCoreError) -> [UUID: Int]
    func savePriceList(_ list: PriceList) async throws(EMCoreError) -> PriceList
    func deletePriceList(id: UUID) async throws(EMCoreError)
    func setListPrice(listId: UUID, itemId: UUID, cents: Int) async throws(EMCoreError)
    func removeListPrice(listId: UUID, itemId: UUID) async throws(EMCoreError)
}

/// Menu reads and administration without exposing a persistence vendor.
public struct MenuCatalog: Sendable {
    private let backend: any MenuCatalogBackend

    package init(backend: any MenuCatalogBackend) {
        self.backend = backend
    }

    public func orderingCatalog() async throws(EMCoreError) -> OrderingCatalog {
        try await backend.orderingCatalog()
    }

    public func categories() async throws(EMCoreError) -> [MenuCategory] {
        try await backend.categories()
    }

    public func items() async throws(EMCoreError) -> [MenuItem] {
        try await backend.items()
    }

    public func setSoldOut(itemId: UUID, _ flag: Bool) async throws(EMCoreError) {
        try await backend.setSoldOut(itemId: itemId, flag)
    }

    public func save(_ input: MenuItemInput) async throws(EMCoreError) -> MenuItem {
        try await backend.save(input)
    }

    public func delete(itemId: UUID) async throws(EMCoreError) {
        try await backend.delete(itemId: itemId)
    }

    public func saveCategory(_ category: MenuCategory) async throws(EMCoreError) -> MenuCategory {
        try await backend.saveCategory(category)
    }

    public func deleteCategory(id: UUID) async throws(EMCoreError) {
        try await backend.deleteCategory(id: id)
    }

    public func setCoverCharge(roomId: UUID, cents: Int) async throws(EMCoreError) {
        try await backend.setCoverCharge(roomId: roomId, cents: cents)
    }


    public func setCounterRoom(roomId: UUID, isCounter: Bool) async throws(EMCoreError) {
        try await backend.setCounterRoom(roomId: roomId, isCounter: isCounter)
    }



    public func saveComboGroup(_ group: ComboGroup) async throws(EMCoreError) -> ComboGroup {
        try await backend.saveComboGroup(group)
    }

    public func deleteComboGroup(id: UUID) async throws(EMCoreError) {
        try await backend.deleteComboGroup(id: id)
    }

    public func saveComboOption(_ option: ComboOption) async throws(EMCoreError) -> ComboOption {
        try await backend.saveComboOption(option)
    }

    public func deleteComboOption(id: UUID) async throws(EMCoreError) {
        try await backend.deleteComboOption(id: id)
    }

    public func resolvePriceList(channel: OrderChannel) async throws(EMCoreError) -> UUID? {
        try await backend.resolvePriceList(channel: channel)
    }

    public func priceOverrides(listId: UUID) async throws(EMCoreError) -> [UUID: Int] {
        try await backend.priceOverrides(listId: listId)
    }

    public func savePriceList(_ list: PriceList) async throws(EMCoreError) -> PriceList {
        try await backend.savePriceList(list)
    }

    public func deletePriceList(id: UUID) async throws(EMCoreError) {
        try await backend.deletePriceList(id: id)
    }

    public func setListPrice(
        listId: UUID,
        itemId: UUID,
        cents: Int
    ) async throws(EMCoreError) {
        try await backend.setListPrice(listId: listId, itemId: itemId, cents: cents)
    }

    public func removeListPrice(listId: UUID, itemId: UUID) async throws(EMCoreError) {
        try await backend.removeListPrice(listId: listId, itemId: itemId)
    }
}
