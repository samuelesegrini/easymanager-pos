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
        sort: Int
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

        public init(name: String, priceDeltaCents: Int) {
            self.name = name
            self.priceDeltaCents = priceDeltaCents
        }
    }
}
