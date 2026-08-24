public import EMMoney

/// Policy operativa per i pagamenti di una sessione di checkout.
///
/// Raccoglie le regole che cambiano fra installazioni, casse o contesti
/// operativi: metodi abilitati, gestione del contante oltre residuo, buoni pasto
/// oltre residuo e POS manuale.
public struct CheckoutPaymentPolicy: Sendable, Equatable {
    /// Metodi di pagamento che il modello può registrare.
    public let enabledMethods: Set<CheckoutPaymentMethod>
    /// Indica se un pagamento in contanti sopra il residuo è accettato calcolando il resto.
    public let acceptsCashOverpaymentWithChange: Bool
    /// Indica se un buono pasto sopra il residuo è accettato perdendo l'eccedenza.
    public let acceptsVoucherOverpaymentWithoutChange: Bool
    /// Indica se un pagamento POS può essere registrato manualmente senza terminale collegato.
    public let allowsManualElectronicReference: Bool

    public init(
        enabledMethods: Set<CheckoutPaymentMethod> = Set(CheckoutPaymentMethod.allCases),
        acceptsCashOverpaymentWithChange: Bool = false,
        acceptsVoucherOverpaymentWithoutChange: Bool = true,
        allowsManualElectronicReference: Bool = true
    ) {
        self.enabledMethods = enabledMethods
        self.acceptsCashOverpaymentWithChange = acceptsCashOverpaymentWithChange
        self.acceptsVoucherOverpaymentWithoutChange = acceptsVoucherOverpaymentWithoutChange
        self.allowsManualElectronicReference = allowsManualElectronicReference
    }

    /// Indica se il metodo specificato è abilitato.
    public func enables(_ method: CheckoutPaymentMethod) -> Bool {
        enabledMethods.contains(method)
    }

    /// Policy compatibile con il comportamento storico di `EMCheckout`.
    public static let standard = CheckoutPaymentPolicy()
}

/// Quotazione di un pagamento prima della registrazione.
///
/// Distingue l'importo consegnato dal cliente dall'importo da registrare sul
/// conto. Serve soprattutto per contante con resto e buoni pasto con eccedenza
/// non restituibile.
public struct CheckoutPaymentQuote: Sendable, Equatable {
    /// Metodo di pagamento quotato.
    public let method: CheckoutPaymentMethod
    /// Importo consegnato o richiesto.
    public let tendered: Money
    /// Importo da registrare come pagamento.
    public let amountToRecord: Money
    /// Resto da consegnare al cliente.
    public let changeDue: Money

    public init(
        method: CheckoutPaymentMethod,
        tendered: Money,
        amountToRecord: Money,
        changeDue: Money = .zero
    ) {
        self.method = method
        self.tendered = tendered
        self.amountToRecord = amountToRecord
        self.changeDue = changeDue
    }
}

/// Calcola l'importo registrabile per un pagamento secondo la policy operativa.
///
/// La funzione è pura e riusabile da UI custom, test e adapter esterni prima di
/// chiamare ``CheckoutModel``.
public func quotePayment(
    method: CheckoutPaymentMethod,
    tendered: Money,
    outstanding: Money,
    policy: CheckoutPaymentPolicy = .standard
) throws(CheckoutFailure) -> CheckoutPaymentQuote {
    guard policy.enables(method) else {
        throw CheckoutFailure.paymentMethodDisabled(method)
    }
    guard tendered > .zero else {
        throw CheckoutFailure.invalidPaymentAmount(method: method, amount: tendered)
    }
    guard outstanding > .zero else {
        throw CheckoutFailure.overpayment(method: method, amount: tendered, outstanding: outstanding)
    }

    if tendered <= outstanding {
        return CheckoutPaymentQuote(method: method, tendered: tendered, amountToRecord: tendered)
    }

    switch method {
    case .contanti where policy.acceptsCashOverpaymentWithChange:
        return CheckoutPaymentQuote(
            method: method,
            tendered: tendered,
            amountToRecord: outstanding,
            changeDue: Money(cents: tendered.cents - outstanding.cents)
        )
    case .buonoPasto where policy.acceptsVoucherOverpaymentWithoutChange:
        return CheckoutPaymentQuote(method: method, tendered: tendered, amountToRecord: outstanding)
    default:
        throw CheckoutFailure.overpayment(method: method, amount: tendered, outstanding: outstanding)
    }
}

/// Verifica che un pagamento registrabile sia positivo e non superi il residuo.
public func validatePaymentRecording(
    method: CheckoutPaymentMethod,
    amount: Money,
    outstanding: Money
) throws(CheckoutFailure) {
    guard amount.cents > 0 else {
        throw CheckoutFailure.invalidPaymentAmount(method: method, amount: amount)
    }
    guard amount <= outstanding else {
        throw CheckoutFailure.overpayment(method: method, amount: amount, outstanding: outstanding)
    }
}
