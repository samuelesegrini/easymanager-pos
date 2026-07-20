import Foundation

/// Documento commerciale da battere su un registratore telematico.
public struct FiscalReceipt: Sendable, Equatable {
    public var lines: [Line]
    public var payments: [Payment]

    public init(lines: [Line], payments: [Payment]) {
        self.lines = lines
        self.payments = payments
    }

    public struct Line: Sendable, Equatable {
        public var description: String
        public var quantity: Int
        public var unitPrice: Money
        /// Reparto fiscale della RT: rappresenta l'aliquota IVA configurata sul
        /// dispositivo. NON è il reparto di produzione (cucina/pizzeria/bar).
        public var department: Int

        public init(description: String, quantity: Int, unitPrice: Money, department: Int) {
            self.description = description
            self.quantity = quantity
            self.unitPrice = unitPrice
            self.department = department
        }

        public var total: Money { Money(cents: unitPrice.cents * quantity) }
    }

    public struct Payment: Sendable, Equatable {
        public var method: PaymentMethod
        public var amount: Money

        public init(method: PaymentMethod, amount: Money) {
            self.method = method
            self.amount = amount
        }
    }

    public var total: Money { lines.reduce(Money.zero) { $0 + $1.total } }
}

public enum PaymentMethod: String, Sendable, Equatable, CaseIterable {
    case contanti, elettronico, nonRiscosso
}

/// Esito di uno scontrino andato a buon fine.
public struct FiscalOutcome: Sendable, Equatable {
    public var documentNumber: String
    public var zNumber: String?

    public init(documentNumber: String, zNumber: String? = nil) {
        self.documentNumber = documentNumber
        self.zNumber = zNumber
    }
}

/// Esito di un pagamento su POS.
public enum PaymentOutcome: Sendable, Equatable {
    case approved(reference: String)
    case declined(reason: String)
    case cancelled
}
