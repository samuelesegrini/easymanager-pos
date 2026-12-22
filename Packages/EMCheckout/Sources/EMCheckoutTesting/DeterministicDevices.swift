public import EMCheckout
public import EMMoney

/// Registratore fiscale deterministico per test, preview e documentazione.
///
/// Registra ogni documento ricevuto e assegna numeri progressivi stabili. Non
/// simula errori di rete o di carta: per quei casi i test devono usare un doppio
/// specializzato.
public actor MockCheckoutFiscalDevice: CheckoutFiscalIssuing {
    private var receipts: [CheckoutFiscalReceipt] = []
    private var refunds: [CheckoutFiscalRefund] = []
    private var nextDocumentNumber: Int
    private let documentPrefix: String

    public init(
        documentPrefix: String = "DOC",
        firstDocumentNumber: Int = 1
    ) {
        self.documentPrefix = documentPrefix
        self.nextDocumentNumber = firstDocumentNumber
    }

    public func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance {
        switch document {
        case .sale(let receipt): receipts.append(receipt)
        case .refund(let refund): refunds.append(refund)
        }
        let documentNumber = "\(documentPrefix)-\(nextDocumentNumber)"
        nextDocumentNumber += 1
        return CheckoutFiscalIssuance(documentNumber: documentNumber)
    }

    public func issuedReceipts() -> [CheckoutFiscalReceipt] {
        receipts
    }

    public func issuedRefunds() -> [CheckoutFiscalRefund] {
        refunds
    }
}

/// POS deterministico per test e preview.
public struct MockCheckoutPaymentDevice: CheckoutPaymentAuthorizing {
    private let outcome: CheckoutPaymentAuthorization

    public init(
        outcome: CheckoutPaymentAuthorization = .approved(reference: "POS-PREVIEW")
    ) {
        self.outcome = outcome
    }

    public func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization {
        outcome
    }
}

/// Un POS che perde la risposta: la carta parte e la cassa non sa com'è finita.
///
/// Serve a provare la strada che con un terminale vero capita una volta al mese:
/// l'importo è arrivato, il Wi-Fi no.
public actor UnresponsiveCheckoutPaymentDevice: CheckoutPaymentAuthorizing {
    private let record: CheckoutTerminalRecord?
    private var requested: [Money] = []

    /// - Parameter record: Che cosa risponde il terminale quando gli si chiede
    ///   dell'ultima operazione.
    public init(lastOperation record: CheckoutTerminalRecord? = nil) {
        self.record = record
    }

    public func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization {
        requested.append(amount)
        return .uncertain(reason: "no-response")
    }

    public func lastOperation() async throws -> CheckoutTerminalRecord? { record }

    /// Gli importi mandati, in ordine: più di uno è un doppio addebito possibile.
    public func requestedAmounts() -> [Money] { requested }
}
