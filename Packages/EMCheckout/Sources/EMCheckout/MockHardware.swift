#if MockHardware
public import EMHardwareKit

/// Registratore fiscale deterministico per test, preview e documentazione.
///
/// Registra ogni documento ricevuto e assegna numeri progressivi stabili. Non
/// simula errori di rete o di carta: per quei casi i test devono usare un doppio
/// specializzato.
public actor MockCheckoutFiscalDevice: FiscalDevice {
    private var receipts: [FiscalReceipt] = []
    private var nextDocumentNumber: Int
    private let documentPrefix: String

    public init(documentPrefix: String = "DOC", firstDocumentNumber: Int = 1) {
        self.documentPrefix = documentPrefix
        self.nextDocumentNumber = firstDocumentNumber
    }

    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        receipts.append(receipt)
        let documentNumber = "\(documentPrefix)-\(nextDocumentNumber)"
        nextDocumentNumber += 1
        return FiscalOutcome(documentNumber: documentNumber)
    }

    public func dailyClose() async throws {}

    public func checkHealth() async throws {}

    public func issuedReceipts() -> [FiscalReceipt] {
        receipts
    }
}

/// POS deterministico per test e preview.
public struct MockCheckoutPaymentDevice: PaymentDevice {
    private let outcome: PaymentOutcome

    public init(outcome: PaymentOutcome = .approved(reference: "POS-PREVIEW")) {
        self.outcome = outcome
    }

    public func pay(_ amount: Money) async throws -> PaymentOutcome {
        outcome
    }
}

/// Sorgente barcode deterministica che emette una sequenza finita di codici.
public struct MockCheckoutScanDevice: ScanDevice {
    public let codes: AsyncStream<String>

    public init(codes: [String]) {
        self.codes = AsyncStream { continuation in
            for code in codes {
                continuation.yield(code)
            }
            continuation.finish()
        }
    }
}
#endif
