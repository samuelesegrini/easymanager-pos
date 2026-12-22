internal import Foundation
public import EMOrderTaking

/// Categorie dimostrative per preview, test e documentazione.
public extension MenuCategory {
    static let previewAntipasti = MenuCategory(id: UUID(), name: "Antipasti", sort: 0)
    static let previewPrimi = MenuCategory(id: UUID(), name: "Primi", sort: 1)
    static let previewList = [previewAntipasti, previewPrimi]
}

/// Piatti dimostrativi, con e senza varianti e uno esaurito.
public extension MenuItem {
    static let previewList: [MenuItem] = [
        MenuItem(
            id: UUID(), categoryId: MenuCategory.previewAntipasti.id,
            name: "Bruschetta", priceCents: 600, vatRate: 10, department: "cucina",
            variants: [], allergens: [.glutine], soldOut: false, sort: 0
        ),
        MenuItem(
            id: UUID(), categoryId: MenuCategory.previewAntipasti.id,
            name: "Tagliere misto", priceCents: 1_400, vatRate: 10, department: "cucina",
            variants: [.init(name: "Porzione doppia", priceDeltaCents: 500)],
            allergens: [.latte], soldOut: false, sort: 1
        ),
        MenuItem(
            id: UUID(), categoryId: MenuCategory.previewPrimi.id,
            name: "Carbonara", priceCents: 1_200, vatRate: 10, department: "cucina",
            variants: [
                .init(name: "Senza guanciale", priceDeltaCents: 0),
                .init(name: "Extra pecorino", priceDeltaCents: 200),
            ],
            allergens: [.uova, .glutine], soldOut: false, sort: 0
        ),
        MenuItem(
            id: UUID(), categoryId: MenuCategory.previewPrimi.id,
            name: "Gnocchi (finiti)", priceCents: 1_100, vatRate: 10, department: "cucina",
            variants: [], allergens: [], soldOut: true, soldOutAt: .now, sort: 1
        ),
        MenuItem(
            id: UUID(), categoryId: MenuCategory.previewPrimi.id,
            name: "Tagliata", priceCents: 2_000, vatRate: 10, department: "cucina",
            variants: [
                .init(name: "Al sangue", priceDeltaCents: 0, group: "Cottura"),
                .init(name: "Media", priceDeltaCents: 0, group: "Cottura"),
                .init(name: "Senza sale", priceDeltaCents: 0),
            ],
            allergens: [], soldOut: false, sort: 2,
            variantGroups: [.init(name: "Cottura")]
        ),
    ]

    static var previewWithVariants: MenuItem { previewList[2] }
    static var previewWithRequiredChoice: MenuItem { previewList[4] }
    static var previewPlain: MenuItem { previewList[0] }
}
