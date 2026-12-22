public import Foundation

/// User-authored menu-item data; a missing identifier creates a new item.
public struct MenuItemInput: Sendable {
    public var id: UUID?
    public var categoryId: UUID
    public var name: String
    public var priceCents: Int
    public var vatRate: Double
    public var department: String
    public var variants: [MenuItem.Variant]
    public var variantGroups: [MenuItem.VariantGroup]
    public var allergens: [Allergen]
    public var sort: Int

    public init(
        id: UUID?,
        categoryId: UUID,
        name: String,
        priceCents: Int,
        vatRate: Double,
        department: String,
        variants: [MenuItem.Variant],
        allergens: [Allergen],
        sort: Int,
        variantGroups: [MenuItem.VariantGroup] = []
    ) {
        self.id = id
        self.categoryId = categoryId
        self.name = name
        self.priceCents = priceCents
        self.vatRate = vatRate
        self.department = department
        self.variants = variants
        self.allergens = allergens
        self.sort = sort
        self.variantGroups = variantGroups
    }

    public init(from item: MenuItem, priceCents: Int? = nil, name: String? = nil) {
        id = item.id
        categoryId = item.categoryId
        self.name = name ?? item.name
        self.priceCents = priceCents ?? item.priceCents
        vatRate = item.vatRate
        department = item.department
        variants = item.variants
        allergens = item.allergens
        sort = item.sort
        variantGroups = item.variantGroups
    }
}
