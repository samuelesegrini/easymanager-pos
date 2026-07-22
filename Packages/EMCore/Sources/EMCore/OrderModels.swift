import Foundation

public struct Room: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    public let name: String
    public let sort: Int

    public init(id: UUID, name: String, sort: Int) {
        self.id = id
        self.name = name
        self.sort = sort
    }
}

public struct TableStatus: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let tableId: UUID
    public let roomId: UUID
    public let name: String
    public let seats: Int
    public let posX: Double
    public let posY: Double
    public let shape: String
    public let orderId: UUID?
    public let covers: Int?
    public let openedAt: Date?
    public let occupied: Bool

    public var id: UUID { tableId }

    public init(tableId: UUID, roomId: UUID, name: String, seats: Int,
                posX: Double, posY: Double, shape: String, orderId: UUID?,
                covers: Int?, openedAt: Date?, occupied: Bool) {
        self.tableId = tableId
        self.roomId = roomId
        self.name = name
        self.seats = seats
        self.posX = posX
        self.posY = posY
        self.shape = shape
        self.orderId = orderId
        self.covers = covers
        self.openedAt = openedAt
        self.occupied = occupied
    }

    enum CodingKeys: String, CodingKey {
        case name, seats, shape, covers, occupied
        case tableId = "table_id"
        case roomId = "room_id"
        case posX = "pos_x"
        case posY = "pos_y"
        case orderId = "order_id"
        case openedAt = "opened_at"
    }
}

public enum OrderChannel: String, Codable, Sendable, CaseIterable {
    case sala, asporto, delivery
}

public enum OrderStatus: String, Codable, Sendable, CaseIterable {
    case aperto, chiuso, annullato
}

public struct Order: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let tableId: UUID?
    public let channel: OrderChannel
    public let covers: Int
    public let waiterId: UUID?
    public let status: OrderStatus
    public let openedAt: Date
    public let closedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, channel, covers, status
        case tableId = "table_id"
        case waiterId = "waiter_id"
        case openedAt = "opened_at"
        case closedAt = "closed_at"
    }
}

public struct OrderVariant: Codable, Sendable, Equatable, Hashable {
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

public enum OrderLineStatus: String, Codable, Sendable, CaseIterable {
    case inviata
    case inPreparazione = "in_preparazione"
    case pronta
    case servita
}

public struct OrderLine: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let orderId: UUID
    public let menuItemId: UUID
    public let itemName: String
    public let unitPriceCents: Int
    public let department: String
    public let quantity: Int
    public let variants: [OrderVariant]
    public let note: String?
    public let course: Int
    public let status: OrderLineStatus
    public let createdAt: Date

    public init(
        id: UUID,
        orderId: UUID,
        menuItemId: UUID,
        itemName: String,
        unitPriceCents: Int,
        department: String,
        quantity: Int,
        variants: [OrderVariant],
        note: String?,
        course: Int,
        status: OrderLineStatus,
        createdAt: Date
    ) {
        self.id = id
        self.orderId = orderId
        self.menuItemId = menuItemId
        self.itemName = itemName
        self.unitPriceCents = unitPriceCents
        self.department = department
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.course = course
        self.status = status
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, department, quantity, variants, note, course, status
        case orderId = "order_id"
        case menuItemId = "menu_item_id"
        case itemName = "item_name"
        case unitPriceCents = "unit_price_cents"
        case createdAt = "created_at"
    }
}

public struct NewOrderLine: Codable, Sendable, Equatable {
    public let menuItemId: UUID
    public let quantity: Int
    public let variants: [OrderVariant]
    public let note: String?
    public let course: Int

    public init(menuItemId: UUID, quantity: Int,
                variants: [OrderVariant] = [], note: String? = nil,
                course: Int = 1) {
        self.menuItemId = menuItemId
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.course = course
    }

    enum CodingKeys: String, CodingKey {
        case quantity, variants, note, course
        case menuItemId = "menu_item_id"
    }
}
