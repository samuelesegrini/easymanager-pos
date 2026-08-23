internal import EMCheckout
public import EMHardwareKit
public import EMFiscalIT
public import EMMoney

/// Registratore fiscale deterministico per test, preview e documentazione.
///
/// Registra ogni documento ricevuto e assegna numeri progressivi stabili. Non
/// simula errori di rete o di carta: per quei casi i test devono usare un doppio
/// specializzato.
public actor MockCheckoutFiscalDevice: FiscalDevice {
    /// Identificativo dell'**istanza**: due doppi nello stesso test sono due
    /// dispositivi, e l'hub li serializza separatamente.
    public nonisolated let id: HardwareDeviceID
    private var receipts: [FiscalReceipt] = []
    private var nextDocumentNumber: Int
    private let documentPrefix: String

    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-checkout-fiscal"),
        documentPrefix: String = "DOC",
        firstDocumentNumber: Int = 1
    ) {
        self.id = id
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

    /// Sempre pronto: è un doppio deterministico, non simula guasti.
    public nonisolated func status() async -> HardwareStatus { .ready }

    public func issuedReceipts() -> [FiscalReceipt] {
        receipts
    }
}

/// POS deterministico per test e preview.
public struct MockCheckoutPaymentDevice: PaymentDevice {
    public let id: HardwareDeviceID
    private let outcome: PaymentOutcome

    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-checkout-pos"),
        outcome: PaymentOutcome = .approved(reference: "POS-PREVIEW")
    ) {
        self.id = id
        self.outcome = outcome
    }

    public func pay(_ amount: Money) async throws -> PaymentOutcome {
        outcome
    }

    public func status() async -> HardwareStatus { .ready }
}

/// Sorgente barcode deterministica che emette una sequenza finita di codici.
public struct MockCheckoutScanDevice: ScanDevice {
    public let id: HardwareDeviceID
    private let codes: [String]

    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-checkout-scan"),
        codes: [String]
    ) {
        self.id = id
        self.codes = codes
    }

    /// Apre una sessione che emette i codici configurati e finisce.
    ///
    /// È un metodo e non una proprietà perché aprirla ha un effetto: ogni
    /// chiamata è una sessione indipendente, e due lettori non si rubano i
    /// codici a vicenda.
    public func scan() -> AsyncStream<String> {
        AsyncStream { continuation in
            for code in codes {
                continuation.yield(code)
            }
            continuation.finish()
        }
    }

    public func status() async -> HardwareStatus { .ready }
}
