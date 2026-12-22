public import EMMoney
public import Foundation

/// Result of authorizing an electronic checkout payment.
public enum CheckoutPaymentAuthorization: Sendable, Equatable {
    case approved(reference: String)
    case declined(reason: String)
    case cancelled
    /// The amount left the checkout but its outcome is unknown. This is **not**
    /// a refusal: the customer may have paid, so the payment must be verified
    /// before anyone tries again.
    case uncertain(reason: String)
}

/// Thrown by a ``CheckoutPaymentAuthorizing`` that can guarantee the amount never
/// reached the terminal. Only this error lets the cashier try the card again.
public struct CheckoutPaymentNotSent: Error, Sendable, Equatable {
    public let reason: String

    public init(reason: String) {
        self.reason = reason
    }
}

/// Electronic authorization capability consumed by Checkout.
public protocol CheckoutPaymentAuthorizing: Sendable {
    /// A stable identity for the physical terminal. A terminal remembers one
    /// operation, so an unresolved payment blocks every other one sent to it.
    var terminalID: String { get async }

    /// What the cashier reads when the checkout has more than one terminal.
    var displayName: String { get }

    /// Asks the terminal to charge an amount.
    ///
    /// - Throws: ``CheckoutPaymentNotSent`` when the amount never reached the
    ///   terminal. Any other error is treated as an unknown outcome.
    func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization

    /// The last operation the terminal remembers, or `nil` when there is none.
    func lastOperation() async throws -> CheckoutTerminalRecord?
}

/// Thrown by terminals that cannot report their last operation.
public struct CheckoutTerminalInquiryUnsupported: Error, Sendable, Equatable {
    public init() {}
}

public extension CheckoutPaymentAuthorizing {
    var terminalID: String { "terminal" }

    var displayName: String { "POS" }

    func lastOperation() async throws -> CheckoutTerminalRecord? {
        throw CheckoutTerminalInquiryUnsupported()
    }
}

/// Thrown by a ``CheckoutFiscalIssuing`` that can guarantee nothing was printed.
public struct CheckoutFiscalNotPrinted: Error, Sendable, Equatable {
    /// Text the cashier can read: paper out, cover open, a refused field.
    public let message: String

    public init(message: String) {
        self.message = message
    }
}

public enum CheckoutFiscalPaymentMethod: String, Sendable, Equatable, CaseIterable {
    case contanti
    case elettronico
    case nonRiscosso
    case buonoPasto
}

/// A sale receipt expressed without an Italian fiscal-driver dependency.
public struct CheckoutFiscalReceipt: Sendable, Equatable {
    public let lines: [Line]
    public let payments: [Payment]
    public let reference: Reference?
    /// Customer data to print on the document, when the customer asked for it.
    public let customer: CheckoutReceiptCustomer?

    public init(
        lines: [Line],
        payments: [Payment],
        reference: Reference? = nil,
        customer: CheckoutReceiptCustomer? = nil
    ) {
        self.lines = lines
        self.payments = payments
        self.reference = reference
        self.customer = customer
    }

    public struct Reference: Sendable, Equatable {
        public let documentNumber: String
        public let date: Date

        public init(documentNumber: String, date: Date) {
            self.documentNumber = documentNumber
            self.date = date
        }
    }

    public struct Line: Sendable, Equatable {
        /// Fiscal meaning of the row. Negative values require an explicit
        /// discount row; they cannot masquerade as ordinary sales.
        public enum Kind: Sendable, Equatable {
            case item
            case discount
        }

        public let kind: Kind
        public let description: String
        public let quantity: Int
        public let unitPrice: Money
        public let department: Int

        public init(
            description: String,
            quantity: Int,
            unitPrice: Money,
            department: Int,
            kind: Kind = .item
        ) throws(CheckoutFiscalValidationFailure) {
            guard quantity >= 0 else { throw .quantityNegative }
            switch kind {
            case .item:
                guard unitPrice >= .zero else { throw .unitPriceNegative }
            case .discount:
                guard unitPrice < .zero else { throw .discountUnitPriceNotNegative }
            }
            guard let total = unitPrice.multiplied(by: quantity),
                  total.cents.magnitude <= UInt(CheckoutFiscalReceipt.maxDocumentCents)
            else { throw .lineTotalOutOfRange }
            self.kind = kind
            self.description = description
            self.quantity = quantity
            self.unitPrice = unitPrice
            self.department = department
        }

        public var total: Money { unitPrice.multiplied(by: quantity) ?? .zero }
    }

    public struct Payment: Sendable, Equatable {
        public let method: CheckoutFiscalPaymentMethod
        public let amount: Money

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
    case unitPriceNegative
    case discountUnitPriceNotNegative
    case lineTotalOutOfRange
}

public struct CheckoutFiscalRefund: Sendable, Equatable {
    public let lines: [CheckoutFiscalReceipt.Line]
    public let originalDocumentNumber: String
    public let originalDate: Date
    /// Which bill items the lines give back, so a later refund starts from what
    /// is left. Empty when the refund does not come from a bill.
    public let items: [CheckoutRefundedItem]

    public init(
        lines: [CheckoutFiscalReceipt.Line],
        originalDocumentNumber: String,
        originalDate: Date,
        items: [CheckoutRefundedItem] = []
    ) {
        self.items = items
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
    public let documentNumber: String
    public let zNumber: String?
    public let transmission: CheckoutFiscalTransmission
    public let transmissionDetail: String?
    public let rawResponse: String?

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
