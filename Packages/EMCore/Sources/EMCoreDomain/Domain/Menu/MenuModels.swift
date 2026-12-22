public import Foundation

/// A category used to group menu items.
public struct MenuCategory: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let sort: Int

    public init(id: UUID, name: String, sort: Int) {
        self.id = id
        self.name = name
        self.sort = sort
    }
}

/// A saved dish or drink in the authoritative menu.
public struct MenuItem: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let categoryId: UUID
    public let name: String
    public let priceCents: Int
    /// VAT percentage, such as `10.0` for ten percent.
    @AliquotaIVA public private(set) var vatRate: Double
    public let department: String
    public let variants: [Variant]
    /// Le regole di scelta delle varianti; vuoto se sono tutte libere.
    public let variantGroups: [VariantGroup]
    public let allergens: [Allergen]
    public let soldOut: Bool
    public let soldOutAt: Date?
    public let sort: Int

    public init(
        id: UUID,
        categoryId: UUID,
        name: String,
        priceCents: Int,
        vatRate: Double,
        department: String,
        variants: [Variant],
        allergens: [Allergen],
        soldOut: Bool,
        soldOutAt: Date? = nil,
        sort: Int,
        variantGroups: [VariantGroup] = []
    ) {
        self.id = id
        self.categoryId = categoryId
        self.name = name
        self.priceCents = priceCents
        self.vatRate = vatRate
        self.department = department
        self.variants = variants
        self.allergens = allergens
        self.soldOut = soldOut
        self.soldOutAt = soldOutAt
        self.sort = sort
        self.variantGroups = variantGroups
    }

    // Scritto a mano per `variantGroups`: un menù salvato sull'iPad prima dei
    // gruppi non ce l'ha, e deve restare leggibile senza rete.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        categoryId = try container.decode(UUID.self, forKey: .categoryId)
        name = try container.decode(String.self, forKey: .name)
        priceCents = try container.decode(Int.self, forKey: .priceCents)
        _vatRate = try container.decode(AliquotaIVA.self, forKey: .vatRate)
        department = try container.decode(String.self, forKey: .department)
        variants = try container.decode([Variant].self, forKey: .variants)
        allergens = try container.decode([Allergen].self, forKey: .allergens)
        soldOut = try container.decode(Bool.self, forKey: .soldOut)
        soldOutAt = try container.decodeIfPresent(Date.self, forKey: .soldOutAt)
        sort = try container.decode(Int.self, forKey: .sort)
        variantGroups = try container.decodeIfPresent(
            [VariantGroup].self, forKey: .variantGroups) ?? []
    }

    /// Whether a daily sold-out marker applies today in the restaurant time zone.
    public var isSoldOut: Bool {
        guard soldOut else { return false }
        guard let soldOutAt else { return true }
        return Self.restaurantCalendar.isDateInToday(soldOutAt)
    }

    private static let restaurantCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        return calendar
    }()

    public struct Variant: Codable, Sendable, Equatable, Hashable {
        public let name: String
        public let priceDeltaCents: Int
        /// Il ``VariantGroup`` a cui appartiene; `nil` se è libera.
        public let group: String?

        public init(name: String, priceDeltaCents: Int, group: String? = nil) {
            self.name = name
            self.priceDeltaCents = priceDeltaCents
            self.group = group
        }
    }

    /// Un gruppo di varianti con la sua regola: `min = max = 1` è «scegli una».
    ///
    /// Le varianti vi appartengono per nome, con ``Variant/group``.
    public struct VariantGroup: Codable, Sendable, Equatable, Hashable, Identifiable {
        public var name: String
        /// Quante scelte servono come minimo; `0` rende il gruppo facoltativo.
        public var minChoices: Int
        /// Quante se ne possono fare al massimo.
        public var maxChoices: Int
        public var id: String { name }

        public init(name: String, minChoices: Int = 1, maxChoices: Int = 1) {
            self.name = name
            self.minChoices = minChoices
            self.maxChoices = maxChoices
        }
    }
}

#if DEBUG
public extension MenuCategory {
    static let previewAntipasti = MenuCategory(id: UUID(), name: "Antipasti", sort: 0)
    static let previewPrimi = MenuCategory(id: UUID(), name: "Primi", sort: 1)
    static let previewList = [previewAntipasti, previewPrimi]
}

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
    ]

    static var previewWithVariants: MenuItem { previewList[2] }
    static var previewPlain: MenuItem { previewList[0] }
}
#endif
