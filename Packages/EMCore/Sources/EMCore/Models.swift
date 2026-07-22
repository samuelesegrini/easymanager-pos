import Foundation

public enum StationRole: String, Codable, Sendable, CaseIterable {
    case cassa, sala, cucina, admin
}

public struct Station: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let role: StationRole
    public let department: String?
    public let authUserId: UUID?
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, role, department
        case authUserId = "auth_user_id"
        case createdAt = "created_at"
    }
}

// Hashable perché la UnlockView (Task 9) lo usa come tag di un Picker.
public struct Staff: Codable, Sendable, Identifiable, Hashable {
    public let id: UUID
    public let name: String
    public let permissions: [String]
    public let active: Bool
}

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

public struct MenuItem: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let categoryId: UUID
    public let name: String
    public let priceCents: Int
    public let vatRate: Double
    public let department: String
    public let variants: [Variant]
    public let allergens: [String]
    public let soldOut: Bool
    public let sort: Int

    public init(id: UUID, categoryId: UUID, name: String, priceCents: Int,
                vatRate: Double, department: String, variants: [Variant],
                allergens: [String], soldOut: Bool, sort: Int) {
        self.id = id
        self.categoryId = categoryId
        self.name = name
        self.priceCents = priceCents
        self.vatRate = vatRate
        self.department = department
        self.variants = variants
        self.allergens = allergens
        self.soldOut = soldOut
        self.sort = sort
    }

    public struct Variant: Codable, Sendable, Equatable, Hashable {
        public let name: String
        public let priceDeltaCents: Int

        public init(name: String, priceDeltaCents: Int) {
            self.name = name
            self.priceDeltaCents = priceDeltaCents
        }

        enum CodingKeys: String, CodingKey {
            case name
            case priceDeltaCents = "price_delta_cents"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, department, variants, allergens, sort
        case categoryId = "category_id"
        case priceCents = "price_cents"
        case vatRate = "vat_rate"
        case soldOut = "sold_out"
    }
}

#if DEBUG
// Dati finti per le preview. Vivono qui perché il memberwise init di queste
// struct è internal: senza, il target App non potrebbe costruirsele.
public extension Station {
    static let previewCassa = Station(
        id: UUID(), name: "Cassa 1", role: .cassa, department: nil,
        authUserId: nil, createdAt: Date())
}

public extension Staff {
    static let previewMario = Staff(
        id: UUID(), name: "Mario", permissions: ["cassa"], active: true)
    static let previewList = [
        previewMario,
        Staff(id: UUID(), name: "Giulia", permissions: ["sala"], active: true),
        Staff(id: UUID(), name: "Ahmed", permissions: ["cucina"], active: true),
    ]
}
#endif

/// Decoder allineato al formato date/JSON di PostgREST.
public let emJSONDecoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { decoder in
        let s = try decoder.singleValueContainer().decode(String.self)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: s) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: s) { return date }
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                debugDescription: "Data non ISO8601: \(s)"))
    }
    return d
}()
