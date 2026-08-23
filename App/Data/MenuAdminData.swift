import Foundation
import EMCore
import EMCoreDomain

/// Il menù per intero, in una lettura sola.
///
/// Le schermate del menù non guardano mai una cosa alla volta: la lista mostra
/// categorie e piatti insieme, i listini mostrano i prezzi contro i piatti, la
/// composizione mostra gruppi e opzioni. Chiederle separatamente significa
/// disegnare uno stato in cui metà del menù è arrivata e metà no.
struct MenuAdminCatalog: Sendable, Equatable {
    var categories: [MenuCategory] = []
    var items: [MenuItem] = []
    var priceLists: [PriceList] = []
    var comboGroups: [ComboGroup] = []
    var comboOptions: [ComboOption] = []
}

/// La superficie del menù posseduta dall'app.
protocol MenuAdminData: Sendable {
    func catalog() async throws(AdminDataFailure) -> MenuAdminCatalog
    func listPrices(listID: UUID) async throws(AdminDataFailure) -> [UUID: Int]

    func save(_ input: MenuItemInput) async throws(AdminDataFailure) -> MenuItem
    func deleteItem(id: UUID) async throws(AdminDataFailure)
    func setSoldOut(itemID: UUID, _ flag: Bool) async throws(AdminDataFailure)

    func saveCategory(_ category: MenuCategory) async throws(AdminDataFailure) -> MenuCategory
    func deleteCategory(id: UUID) async throws(AdminDataFailure)

    func savePriceList(_ list: PriceList) async throws(AdminDataFailure) -> PriceList
    func deletePriceList(id: UUID) async throws(AdminDataFailure)
    func setListPrice(listID: UUID, itemID: UUID, cents: Int) async throws(AdminDataFailure)
    func removeListPrice(listID: UUID, itemID: UUID) async throws(AdminDataFailure)

    func saveComboGroup(_ group: ComboGroup) async throws(AdminDataFailure) -> ComboGroup
    func deleteComboGroup(id: UUID) async throws(AdminDataFailure)
    func saveComboOption(_ option: ComboOption) async throws(AdminDataFailure) -> ComboOption
    func deleteComboOption(id: UUID) async throws(AdminDataFailure)
}

/// Adapter EMCore per la superficie del menù.
struct EMCoreMenuAdminData: MenuAdminData {
    let menu: MenuCatalog

    func catalog() async throws(AdminDataFailure) -> MenuAdminCatalog {
        let catalog = try await admin { try await menu.orderingCatalog() }
        return MenuAdminCatalog(
            categories: catalog.categories,
            items: catalog.items,
            priceLists: catalog.priceLists,
            comboGroups: catalog.comboGroups,
            comboOptions: catalog.comboOptions
        )
    }

    func listPrices(listID: UUID) async throws(AdminDataFailure) -> [UUID: Int] {
        try await admin { try await menu.priceOverrides(listId: listID) }
    }

    func save(_ input: MenuItemInput) async throws(AdminDataFailure) -> MenuItem {
        try await admin { try await menu.save(input) }
    }

    func deleteItem(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await menu.delete(itemId: id) }
    }

    func setSoldOut(itemID: UUID, _ flag: Bool) async throws(AdminDataFailure) {
        try await admin { try await menu.setSoldOut(itemId: itemID, flag) }
    }

    func saveCategory(_ category: MenuCategory) async throws(AdminDataFailure) -> MenuCategory {
        try await admin { try await menu.saveCategory(category) }
    }

    func deleteCategory(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await menu.deleteCategory(id: id) }
    }

    func savePriceList(_ list: PriceList) async throws(AdminDataFailure) -> PriceList {
        try await admin { try await menu.savePriceList(list) }
    }

    func deletePriceList(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await menu.deletePriceList(id: id) }
    }

    func setListPrice(listID: UUID, itemID: UUID, cents: Int) async throws(AdminDataFailure) {
        try await admin { try await menu.setListPrice(listId: listID, itemId: itemID, cents: cents) }
    }

    func removeListPrice(listID: UUID, itemID: UUID) async throws(AdminDataFailure) {
        try await admin { try await menu.removeListPrice(listId: listID, itemId: itemID) }
    }

    func saveComboGroup(_ group: ComboGroup) async throws(AdminDataFailure) -> ComboGroup {
        try await admin { try await menu.saveComboGroup(group) }
    }

    func deleteComboGroup(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await menu.deleteComboGroup(id: id) }
    }

    func saveComboOption(_ option: ComboOption) async throws(AdminDataFailure) -> ComboOption {
        try await admin { try await menu.saveComboOption(option) }
    }

    func deleteComboOption(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await menu.deleteComboOption(id: id) }
    }
}
