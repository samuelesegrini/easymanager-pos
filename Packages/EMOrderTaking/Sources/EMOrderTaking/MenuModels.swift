public import Foundation

/// A VAT percentage, expressed as `10` rather than `0.10`.
@propertyWrapper
public struct VATRate: Codable, Sendable, Equatable, Hashable {
    public var wrappedValue: Double

    public init(wrappedValue: Double) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(Double.self)
        guard !(value > 0 && value < 1) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "VAT must be a percentage, for example 10 rather than 0.10."
            )
        }
        wrappedValue = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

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
    @VATRate public private(set) var vatRate: Double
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
        _vatRate = try container.decode(VATRate.self, forKey: .vatRate)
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

    /// Il primo gruppo la cui regola non è rispettata da queste varianti.
    ///
    /// - Returns: Il gruppo da completare (o da sfoltire); `nil` se la scelta va bene.
    public func unsatisfiedVariantGroup<S: Sequence>(
        in chosen: S
    ) -> VariantGroup? where S.Element == Variant {
        variantGroups.first { group in
            let count = chosen.count { $0.group == group.name }
            return count < group.minChoices || count > group.maxChoices
        }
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
