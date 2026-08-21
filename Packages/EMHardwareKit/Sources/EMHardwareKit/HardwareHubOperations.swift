/// High-level one-shot operations routed through ``HardwareHub``.
///
/// These helpers keep callers on the modern hub API without forcing every feature to
/// repeat the same accessor-then-command sequence. They intentionally do not add retry,
/// queuing or UI policy: those decisions belong to orchestration layers above the kit.
public extension HardwareHub {
    /// Stampa un documento non fiscale sul dispositivo configurato per il reparto.
    ///
    /// - Parameters:
    ///   - document: Documento da stampare.
    ///   - department: Chiave di routing della stampante di produzione.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se il reparto non e'
    ///   configurato, oppure l'errore emesso dal driver.
    func print(_ document: PrintDocument, department: String) async throws {
        let device = try printDevice(department: department)
        try await device.print(document)
    }

    /// Emette un documento fiscale usando il dispositivo fiscale principale.
    ///
    /// - Parameter document: Vendita, reso o saldo sospeso da emettere.
    /// - Returns: Esito fiscale restituito dal driver.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se manca il dispositivo
    ///   fiscale, oppure l'errore emesso dal driver.
    func issue(_ document: HardwareFiscalDocument) async throws -> FiscalOutcome {
        let device = try fiscal()
        return try await device.issue(document)
    }

    /// Emette una ricevuta fiscale di vendita usando il dispositivo fiscale principale.
    ///
    /// - Parameter receipt: Ricevuta da battere.
    /// - Returns: Esito fiscale restituito dal driver.
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        try await issue(.sale(receipt))
    }

    /// Emette un reso fiscale usando il dispositivo fiscale principale.
    ///
    /// - Parameter refund: Documento di reso da battere.
    /// - Returns: Esito fiscale restituito dal driver.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        try await issue(.refund(refund))
    }

    /// Esegue la chiusura giornaliera sul dispositivo fiscale principale.
    ///
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se manca il dispositivo
    ///   fiscale, oppure l'errore emesso dal driver.
    func dailyClose() async throws {
        let device = try fiscal()
        try await device.dailyClose()
    }

    /// Interroga l'esito dell'ultima trasmissione telematica del dispositivo fiscale.
    ///
    /// - Returns: Esito normalizzato della trasmissione riportato dal driver.
    func transmissionReport() async throws -> FiscalOutcome {
        let device = try fiscal()
        return try await device.transmissionReport()
    }

    /// Richiede un pagamento elettronico al terminale principale.
    ///
    /// - Parameter amount: Importo da incassare.
    /// - Returns: Esito del terminale di pagamento.
    func pay(_ amount: Money) async throws -> PaymentOutcome {
        let device = try payment()
        return try await device.pay(amount)
    }

    /// Restituisce il flusso codici dello scanner principale.
    ///
    /// - Returns: Stream asincrono emesso dal driver scanner.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se manca lo scanner.
    func scanCodes() throws -> AsyncStream<String> {
        try scanner().codes
    }
}
