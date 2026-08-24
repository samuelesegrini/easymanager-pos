public import EMMoney
public import Foundation

/// Result of authorizing an electronic checkout payment.
public enum CheckoutPaymentAuthorization: Sendable, Equatable {
    case approved(reference: String)
    case declined(reason: String)
    case cancelled
}

/// Electronic authorization capability consumed by Checkout.
public protocol CheckoutPaymentAuthorizing: Sendable {
    func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization
}

public enum CheckoutFiscalPaymentMethod: String, Sendable, Equatable, CaseIterable {
    case contanti
    case elettronico
    case nonRiscosso
    case buonoPasto
}

/// A sale receipt expressed without an Italian fiscal-driver dependency.
public struct CheckoutFiscalReceipt: Sendable, Equatable {
    public var lines: [Line]
    public var payments: [Payment]
    public var reference: Reference?

    public init(lines: [Line], payments: [Payment], reference: Reference? = nil) {
        self.lines = lines
        self.payments = payments
        self.reference = reference
    }

    public struct Reference: Sendable, Equatable {
        public var documentNumber: String
        public var date: Date

        public init(documentNumber: String, date: Date) {
            self.documentNumber = documentNumber
            self.date = date
        }
    }

    public struct Line: Sendable, Equatable {
        public var description: String
        public var quantity: Int
        public var unitPrice: Money
        public var department: Int

        public init(
            description: String,
            quantity: Int,
            unitPrice: Money,
            department: Int
        ) throws(CheckoutFiscalValidationFailure) {
            guard quantity >= 0 else { throw .quantityNegative }
            guard let total = unitPrice.multiplied(by: quantity),
                  total.cents.magnitude <= UInt(CheckoutFiscalReceipt.maxDocumentCents)
            else { throw .lineTotalOutOfRange }
            self.description = description
            self.quantity = quantity
            self.unitPrice = unitPrice
            self.department = department
        }

        public var total: Money { unitPrice.multiplied(by: quantity) ?? .zero }
    }

    public struct Payment: Sendable, Equatable {
        public var method: CheckoutFiscalPaymentMethod
        public var amount: Money

        public init(method: CheckoutFiscalPaymentMethod, amount: Money) {
            self.method = method
            self.amount = amount
        }
    }

    public static let maxDocumentCents = 999_999_999
    public var total: Money { Money.sum(lines.map(\.total)) ?? .zero }
}

public enum CheckoutFiscalValidationFailure: Error, Sendable, Equatable {
    case quantityNegative
    case lineTotalOutOfRange
}

public struct CheckoutFiscalRefund: Sendable, Equatable {
    public var lines: [CheckoutFiscalReceipt.Line]
    public var originalDocumentNumber: String
    public var originalDate: Date

    public init(
        lines: [CheckoutFiscalReceipt.Line],
        originalDocumentNumber: String,
        originalDate: Date
    ) {
        self.lines = lines
        self.originalDocumentNumber = originalDocumentNumber
        self.originalDate = originalDate
    }

    public var total: Money { Money.sum(lines.map(\.total)) ?? .zero }
}

/// A fiscal operation routed by the concrete adapter product.
public enum CheckoutFiscalDocument: Sendable, Equatable {
    case sale(CheckoutFiscalReceipt)
    case refund(CheckoutFiscalRefund)
}

public enum CheckoutFiscalTransmission: String, Sendable, Equatable, CaseIterable {
    case unknown
    case accepted
    case rejected
}

public struct CheckoutFiscalIssuance: Sendable, Equatable {
    public var documentNumber: String
    public var zNumber: String?
    public var transmission: CheckoutFiscalTransmission
    public var transmissionDetail: String?
    public var rawResponse: String?

    public init(
        documentNumber: String,
        zNumber: String? = nil,
        transmission: CheckoutFiscalTransmission = .unknown,
        transmissionDetail: String? = nil,
        rawResponse: String? = nil
    ) {
        self.documentNumber = documentNumber
        self.zNumber = zNumber
        self.transmission = transmission
        self.transmissionDetail = transmissionDetail
        self.rawResponse = rawResponse
    }
}

/// Fiscal issuance capability consumed by Checkout.
public protocol CheckoutFiscalIssuing: Sendable {
    func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance
}
