public import Foundation

public enum OrderChannel: String, Codable, Sendable, CaseIterable {
    case sala
    case asporto
    case delivery
}

public struct OrderVariant: Codable, Sendable, Equatable, Hashable {
    public let name: String
    public let priceDeltaCents: Int

    public init(name: String, priceDeltaCents: Int) {
        self.name = name
        self.priceDeltaCents = priceDeltaCents
    }
}

public enum OrderLineStatus: String, Codable, Sendable, CaseIterable {
    case inviata
    case inPreparazione = "in_preparazione"
    case pronta
    case servita
}

/// A kitchen-owned projection of an order line.
public struct KitchenLine: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let orderId: UUID
    public let itemName: String
    public let quantity: Int
    public let variants: [OrderVariant]
    public let note: String?
    public let department: String
    public let course: Int
    public let status: OrderLineStatus
    public let createdAt: Date
    public let channel: OrderChannel
    public let orderOpenedAt: Date
    public let tableName: String?
    public let parentLineId: UUID?

    public init(
        id: UUID,
        orderId: UUID,
        itemName: String,
        quantity: Int,
        variants: [OrderVariant],
        note: String?,
        department: String,
        course: Int,
        status: OrderLineStatus,
        createdAt: Date,
        channel: OrderChannel,
        orderOpenedAt: Date,
        tableName: String?,
        parentLineId: UUID? = nil
    ) {
        self.id = id
        self.orderId = orderId
        self.itemName = itemName
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.department = department
        self.course = course
        self.status = status
        self.createdAt = createdAt
        self.channel = channel
        self.orderOpenedAt = orderOpenedAt
        self.tableName = tableName
        self.parentLineId = parentLineId
    }
}

#if DEBUG
public extension KitchenLine {
    static func preview(
        _ item: String,
        qty: Int = 1,
        status: OrderLineStatus = .inviata,
        course: Int = 1,
        ageSeconds: TimeInterval = 0,
        table: String? = "12",
        note: String? = nil,
        department: String = "cucina",
        order: UUID = UUID(),
        parent: UUID? = nil
    ) -> KitchenLine {
        KitchenLine(
            id: UUID(), orderId: order, itemName: item, quantity: qty,
            variants: [], note: note, department: department, course: course,
            status: status, createdAt: Date(timeIntervalSinceNow: -ageSeconds),
            channel: .sala, orderOpenedAt: Date(timeIntervalSinceNow: -ageSeconds),
            tableName: table, parentLineId: parent
        )
    }

    static let previewList: [KitchenLine] = [
        .preview("Margherita", qty: 2),
        .preview("Diavola", status: .inPreparazione, ageSeconds: 520),
        .preview("Frittura", qty: 3, ageSeconds: 950, table: "7"),
    ]
}
#endif
