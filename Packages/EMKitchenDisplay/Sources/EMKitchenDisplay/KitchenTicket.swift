public import Foundation

/// Un "ticket" del passe: le righe vive di un singolo ordine — la colonna che il
/// cuoco legge nella vista a ticket.
public struct KitchenTicket: Identifiable, Sendable, Equatable {
    /// L'identificativo dell'ordine: è la chiave del raggruppamento.
    public let id: UUID
    public let tableName: String?
    public let channel: OrderChannel
    /// L'apertura dell'ordine, per l'età del ticket.
    public let openedAt: Date
    /// Le righe, per portata e poi creazione.
    public let lines: [KitchenLine]

    public init(id: UUID, tableName: String?, channel: OrderChannel,
                openedAt: Date, lines: [KitchenLine]) {
        self.id = id
        self.tableName = tableName
        self.channel = channel
        self.openedAt = openedAt
        self.lines = lines
    }

    /// The lines of one course, as the pass reads them.
    public struct Course: Identifiable, Sendable, Equatable {
        public let number: Int
        /// The lines, each choice of a composed menu under its container.
        public let lines: [KitchenLine]
        public var id: Int { number }
        /// `true` while the whole course waits for the dining room's call.
        public var isHeld: Bool { lines.allSatisfy(\.isHeld) }
    }

    /// The ticket split by course, in serving order.
    public var courses: [Course] {
        Dictionary(grouping: lines, by: \.course)
            .sorted { $0.key < $1.key }
            .map { Course(number: $0.key, lines: nestChildren($0.value)) }
    }
}

/// Raggruppa le righe vive in ticket per ordine — i più vecchi prima — e dentro
/// ogni ticket ordina per portata e poi per creazione.
public func kitchenTickets(from lines: [KitchenLine]) -> [KitchenTicket] {
    Dictionary(grouping: lines, by: \.orderId).map { orderId, group in
        let sorted = group.sorted {
            $0.course != $1.course ? $0.course < $1.course : $0.createdAt < $1.createdAt
        }
        // group è non vuoto per costruzione di Dictionary(grouping:).
        let head = sorted[0]
        return KitchenTicket(id: orderId, tableName: head.tableName,
                             channel: head.channel, openedAt: head.orderOpenedAt,
                             lines: sorted)
    }
    .sorted { $0.openedAt < $1.openedAt }
}
