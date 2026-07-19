import Foundation

public enum StationRole: String, Codable, Sendable, CaseIterable {
    case cassa, sala, cucina, admin
}

public struct Station: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let role: StationRole
    public let department: String?
    public let printerMap: [String: String]
    public let authUserId: UUID?
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, role, department
        case printerMap = "printer_map"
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

    public struct Variant: Codable, Sendable, Equatable {
        public let name: String
        public let priceDeltaCents: Int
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
