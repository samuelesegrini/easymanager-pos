public import Foundation

/// La parte di un documento venduta a un'aliquota, IVA compresa.
public struct VATAmount: Codable, Sendable, Equatable, Hashable {
    /// L'aliquota in percentuale (`10.0`), non in frazione.
    public let rate: Double
    public let grossCents: Int

    public init(rate: Double, grossCents: Int) {
        self.rate = rate
        self.grossCents = grossCents
    }

    // Le stesse chiavi nel `jsonb`: `aliquota` e `lordo_cents`.
    private enum CodingKeys: String, CodingKey {
        case rate = "aliquota", grossCents = "lordoCents"
    }
}

/// Come sono tornati i soldi di un reso: serve alla quadratura, perché un
/// rimborso in contanti esce dal cassetto e uno su carta no.
public enum RefundMethod: String, Codable, Sendable, CaseIterable {
    case contanti, pos
}

/// Un conto incassato di cui non risulta nessun documento.
public struct UnfiscalizedOrder: Codable, Sendable, Identifiable, Equatable {
    public let orderId: UUID
    public let tableName: String?
    public let closedAt: Date
    public let totalCents: Int

    public var id: UUID { orderId }

    public init(orderId: UUID, tableName: String?, closedAt: Date, totalCents: Int) {
        self.orderId = orderId
        self.tableName = tableName
        self.closedAt = closedAt
        self.totalCents = totalCents
    }
}
