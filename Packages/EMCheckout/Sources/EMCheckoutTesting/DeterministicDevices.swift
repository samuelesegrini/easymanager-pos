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
