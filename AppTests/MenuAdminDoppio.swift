import Foundation
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Un catalogo di menù che tiene tutto in memoria e registra cosa gli è stato
/// chiesto di scrivere.
///
/// È condiviso da chi guida le schermate di menù e listini: sono superfici
/// diverse dello stesso catalogo, e due doppi separati divergerebbero.
final class MenuDoppio: MenuAdminData, @unchecked Sendable {
    var catalogo: MenuAdminCatalog
    var prezziDiListino: [UUID: Int] = [:]
    /// Quando è valorizzato, ogni scrittura viene rifiutata: è il server che
    /// risponde `42501` a una postazione che non è admin.
    var scritturaRifiutata: AdminDataFailure?

    private(set) var listiniSalvati: [PriceList] = []
    private(set) var listiniEliminati: [UUID] = []
    private(set) var prezziImpostati: [(UUID, Int)] = []
    private(set) var prezziTolti: [UUID] = []
    private(set) var piattiSalvati: [MenuItemInput] = []
    private(set) var piattiEliminati: [UUID] = []

    init(catalogo: MenuAdminCatalog = MenuAdminCatalog()) {
        self.catalogo = catalogo
    }

    private func guardWrite() throws(AdminDataFailure) {
        if let scritturaRifiutata { throw scritturaRifiutata }
    }

    func catalog() async throws(AdminDataFailure) -> MenuAdminCatalog { catalogo }

    func listPrices(listID: UUID) async throws(AdminDataFailure) -> [UUID: Int] {
        prezziDiListino
    }

    func save(_ input: MenuItemInput) async throws(AdminDataFailure) -> MenuItem {
        try guardWrite()
        piattiSalvati.append(input)
        return MenuItem(
            id: input.id ?? UUID(), categoryId: input.categoryId, name: input.name,
            priceCents: input.priceCents, vatRate: input.vatRate,
            department: input.department, variants: input.variants,
            allergens: input.allergens, soldOut: false, sort: input.sort,
            variantGroups: input.variantGroups
        )
    }

    func deleteItem(id: UUID) async throws(AdminDataFailure) {
        try guardWrite()
        piattiEliminati.append(id)
    }

    func setSoldOut(itemID: UUID, _ flag: Bool) async throws(AdminDataFailure) {
        try guardWrite()
    }

    func saveCategory(_ category: MenuCategory) async throws(AdminDataFailure) -> MenuCategory {
        try guardWrite()
        return category
    }

    func deleteCategory(id: UUID) async throws(AdminDataFailure) { try guardWrite() }

    func savePriceList(_ list: PriceList) async throws(AdminDataFailure) -> PriceList {
        try guardWrite()
        listiniSalvati.append(list)
        catalogo.priceLists.append(list)
        return list
    }

    func deletePriceList(id: UUID) async throws(AdminDataFailure) {
        try guardWrite()
        listiniEliminati.append(id)
        catalogo.priceLists.removeAll { $0.id == id }
    }

    func setListPrice(listID: UUID, itemID: UUID, cents: Int) async throws(AdminDataFailure) {
        try guardWrite()
        prezziImpostati.append((itemID, cents))
        prezziDiListino[itemID] = cents
    }

    func removeListPrice(listID: UUID, itemID: UUID) async throws(AdminDataFailure) {
        try guardWrite()
        prezziTolti.append(itemID)
        prezziDiListino[itemID] = nil
    }

    func saveComboGroup(_ group: ComboGroup) async throws(AdminDataFailure) -> ComboGroup {
        try guardWrite()
        return group
    }

    func deleteComboGroup(id: UUID) async throws(AdminDataFailure) { try guardWrite() }

    func saveComboOption(_ option: ComboOption) async throws(AdminDataFailure) -> ComboOption {
        try guardWrite()
        return option
    }

    func deleteComboOption(id: UUID) async throws(AdminDataFailure) { try guardWrite() }
}
