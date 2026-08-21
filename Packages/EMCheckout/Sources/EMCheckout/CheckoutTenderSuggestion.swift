public import EMCore
public import EMHardwareKit

/// Un importo suggerito da mostrare al cassiere per incassare rapidamente.
///
/// I suggerimenti distinguono fra importo esatto e importi sopra residuo che
/// generano resto. Le UI possono usarli per costruire pulsanti rapidi senza
/// conoscere banconote, arrotondamenti o policy dei pagamenti.
public struct CheckoutTenderSuggestion: Sendable, Equatable, Identifiable {
    /// Metodo di pagamento a cui si applica il suggerimento.
    public let method: PaymentMethodDB
    /// Importo che il cliente consegna o che la UI invia al terminale.
    public let tendered: Money
    /// Importo che verrebbe registrato sul conto.
    public let amountToRecord: Money
    /// Resto da consegnare, quando il suggerimento è sopra residuo.
    public let changeDue: Money
    /// Indica se il suggerimento copre esattamente il residuo.
    public let isExact: Bool

    /// Identificativo stabile per `ForEach` e liste SwiftUI.
    nonisolated public var id: String {
        "\(method.rawValue)-\(tendered.cents)-\(amountToRecord.cents)-\(changeDue.cents)"
    }

    nonisolated public init(
        method: PaymentMethodDB,
        tendered: Money,
        amountToRecord: Money,
        changeDue: Money = .zero,
        isExact: Bool
    ) {
        self.method = method
        self.tendered = tendered
        self.amountToRecord = amountToRecord
        self.changeDue = changeDue
        self.isExact = isExact
    }

    nonisolated public static func == (
        lhs: CheckoutTenderSuggestion,
        rhs: CheckoutTenderSuggestion
    ) -> Bool {
        lhs.method == rhs.method &&
        lhs.tendered == rhs.tendered &&
        lhs.amountToRecord == rhs.amountToRecord &&
        lhs.changeDue == rhs.changeDue &&
        lhs.isExact == rhs.isExact
    }
}

/// Costruisce suggerimenti di incasso rapidi secondo policy e residuo.
///
/// - Parameters:
///   - method: Metodo per cui generare suggerimenti.
///   - outstanding: Importo residuo da incassare.
///   - policy: Policy dei pagamenti della cassa.
///   - cashRoundings: Tagli o arrotondamenti da proporre per contante.
/// - Returns: Suggerimenti ordinati per importo consegnato, senza duplicati.
nonisolated public func checkoutTenderSuggestions(
    method: PaymentMethodDB,
    outstanding: Money,
    policy: CheckoutPaymentPolicy = .standard,
    cashRoundings: [Money] = CheckoutTenderSuggestionDefaults.cashRoundings
) -> [CheckoutTenderSuggestion] {
    guard policy.enables(method), outstanding > .zero else { return [] }

    switch method {
    case .contanti:
        return checkoutCashTenderSuggestions(
            outstanding: outstanding,
            policy: policy,
            cashRoundings: cashRoundings
        )
    case .pos:
        return checkoutExactTenderSuggestion(method: method, outstanding: outstanding, policy: policy)
    case .buonoPasto:
        return checkoutExactTenderSuggestion(method: method, outstanding: outstanding, policy: policy)
    case .altro:
        return checkoutExactTenderSuggestion(method: method, outstanding: outstanding, policy: policy)
    }
}

/// Tagli standard usati per proporre importi contanti rapidi.
public enum CheckoutTenderSuggestionDefaults {
    /// Tagli in centesimi: 5, 10, 20, 50 e 100 euro.
    nonisolated public static let cashRoundings: [Money] = [
        Money(cents: 500),
        Money(cents: 1_000),
        Money(cents: 2_000),
        Money(cents: 5_000),
        Money(cents: 10_000),
    ]
}

nonisolated private func checkoutExactTenderSuggestion(
    method: PaymentMethodDB,
    outstanding: Money,
    policy: CheckoutPaymentPolicy
) -> [CheckoutTenderSuggestion] {
    guard let quote = try? quotePayment(
        method: method,
        tendered: outstanding,
        outstanding: outstanding,
        policy: policy
    ) else { return [] }

    return [
        CheckoutTenderSuggestion(
            method: method,
            tendered: quote.tendered,
            amountToRecord: quote.amountToRecord,
            changeDue: quote.changeDue,
            isExact: true
        )
    ]
}

nonisolated private func checkoutCashTenderSuggestions(
    outstanding: Money,
    policy: CheckoutPaymentPolicy,
    cashRoundings: [Money]
) -> [CheckoutTenderSuggestion] {
    var suggestedTendered = [outstanding]
    if policy.acceptsCashOverpaymentWithChange {
        suggestedTendered.append(contentsOf: cashRoundings.filter { $0 > outstanding })
    }

    let uniqueTendered = Array(Set(suggestedTendered)).sorted()
    return uniqueTendered.compactMap { tendered in
        guard let quote = try? quotePayment(
            method: .contanti,
            tendered: tendered,
            outstanding: outstanding,
            policy: policy
        ) else { return nil }

        return CheckoutTenderSuggestion(
            method: .contanti,
            tendered: quote.tendered,
            amountToRecord: quote.amountToRecord,
            changeDue: quote.changeDue,
            isExact: quote.tendered == outstanding
        )
    }
}
