public import Foundation

/// An event received from an external ordering or reservation service.
public struct IntegrationEvent: Sendable, Identifiable, Equatable {
    public let id: UUID
    public let source: String
    public let externalId: String
    public let kind: String
    public let receivedAt: Date
    public let processedAt: Date?
    public let error: String?

    public init(
        id: UUID,
        source: String,
        externalId: String,
        kind: String,
        receivedAt: Date,
        processedAt: Date?,
        error: String?
    ) {
        self.id = id
        self.source = source
        self.externalId = externalId
        self.kind = kind
        self.receivedAt = receivedAt
        self.processedAt = processedAt
        self.error = error
    }

    public var isFailed: Bool { error != nil }
    public var isPending: Bool { processedAt == nil && error == nil }
}

#if DEBUG
public extension IntegrationEvent {
    static func preview(
        _ source: String,
        kind: String = "order.created",
        error: String? = nil,
        processed: Bool = true
    ) -> IntegrationEvent {
        IntegrationEvent(
            id: UUID(),
            source: source,
            externalId: "EXT-\(Int.random(in: 100 ... 999))",
            kind: kind,
            receivedAt: Date(),
            processedAt: processed ? Date() : nil,
            error: error
        )
    }

    static let previewList: [IntegrationEvent] = [
        .preview("deliverect"),
        .preview("thefork", kind: "reservation.created"),
        .preview("deliverect", error: "piatto esterno non mappato: SKU-9"),
        .preview("google", kind: "reservation.created", processed: false),
    ]
}
#endif
