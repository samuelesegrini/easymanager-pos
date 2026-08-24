import Foundation
@testable import EMCore
@testable import EMCoreDomain

extension MenuItem {
    /// Un piatto di comodo per i test di logica pura.
    static func sample(
        soldOut: Bool = false,
        soldOutAt: Date? = nil,
        priceCents: Int = 1000,
        allergens: [Allergen] = []
    ) -> MenuItem {
        MenuItem(id: UUID(), categoryId: UUID(), name: "Piatto",
                 priceCents: priceCents, vatRate: 10.0, department: "cucina",
                 variants: [], allergens: allergens,
                 soldOut: soldOut, soldOutAt: soldOutAt, sort: 0)
    }
}

extension MenuItemInput {
    /// Una bozza valida, da sporcare campo per campo nei test.
    static var sample: MenuItemInput {
        MenuItemInput(id: nil, categoryId: UUID(), name: "Piatto",
                      priceCents: 1000, vatRate: 10.0, department: "cucina",
                      variants: [], allergens: [], sort: 0)
    }
}
