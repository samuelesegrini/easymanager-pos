public import EMMoney
/// Le operazioni una-tantum instradate attraverso ``HardwareHub``.
///
/// Ogni comando qui dentro passa dalla corsia seriale del dispositivo: due
/// chiamate insieme alla stessa stampante si mettono in fila, due stampanti
/// diverse restano parallele. È la ragione per cui questi helper esistono invece
/// di lasciare che ogni feature ripeta «prendi il driver, poi mandagli il
/// comando»: prendere il driver e usarlo fuori dall'hub salta la corsia.
public extension HardwareHub {
    /// Stampa un documento non fiscale sul dispositivo configurato per il reparto.
    ///
    /// - Parameters:
    ///   - document: Documento da stampare.
    ///   - department: Chiave di routing della stampante di produzione.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se il reparto non è
    ///   configurato, oppure l'errore emesso dal driver.
    func print(_ document: PrintDocument, department: String) async throws {
        let device = try printDevice(department: department)
        try await onLane(device.id) { try await device.print(document) }
    }

    /// Richiede un pagamento elettronico.
    ///
    /// - Parameters:
    ///   - amount: Importo da incassare.
    ///   - id: Il terminale scelto, o `nil` per il principale.
    /// - Returns: Esito del terminale di pagamento.
    ///   ``PaymentOutcome/uncertain(reason:)`` non autorizza a riprovare.
    func pay(_ amount: Money, on id: HardwareDeviceID? = nil) async throws -> PaymentOutcome {
        let device = try payment(id)
        return try await onLane(device.id) { try await device.pay(amount) }
    }

    /// Chiede al terminale com'è finita la sua ultima operazione.
    ///
    /// - Parameter id: Il terminale da interrogare, o `nil` per il principale.
    /// - Throws: ``HardwareIssue/unsupportedCapability(_:)`` se il terminale non
    ///   lo sa dire, oppure l'errore emesso dal driver.
    func lastPayment(on id: HardwareDeviceID? = nil) async throws -> PaymentRecord? {
        guard let device = try payment(id) as? any PaymentInquiryDevice else {
            throw HardwareIssue.unsupportedCapability(.paymentInquiry)
        }
        return try await onLane(device.id) { try await device.lastPayment() }
    }

    /// Apre il cassetto dei contanti collegato alla postazione.
    ///
    /// - Throws: ``HardwareIssue/unsupportedCapability(_:)`` se nessun
    ///   dispositivo è stato indicato con ``assignCashDrawer(to:)``.
    func openCashDrawer() async throws {
        let device = try cashDrawer()
        try await onLane(device.id) { try await device.openDrawer() }
    }

    /// Mostra una riga sul display cliente della postazione.
    ///
    /// - Parameters:
    ///   - text: Testo già localizzato dal chiamante.
    ///   - total: Totale da affiancare, quando il momento ne ha uno.
    func display(_ text: String, total: Money? = nil) async throws {
        let device = try customerDisplay()
        try await onLane(device.id) { try await device.display(text, total: total) }
    }

    /// Apre una sessione di scansione sullo scanner principale.
    ///
    /// - Returns: Flusso asincrono dei codici della sessione.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se manca lo scanner.
    /// - Note: Il flusso **non** passa dalla corsia: una sessione di scansione
    ///   dura quanto l'operatore, e tenere occupato il dispositivo per tutto quel
    ///   tempo bloccherebbe anche la diagnostica. Lo scanner è l'unico
    ///   dispositivo del kit che produce invece di consumare, e non ha un buffer
    ///   da intrecciare.
    func scanCodes() throws -> AsyncStream<String> {
        try scanner().scan()
    }
}

/// Sessioni: più comandi allo stesso dispositivo, senza che nessun altro si infili.
///
/// Le operazioni pubbliche dell'hub garantiscono che *un* comando non si
/// sovrapponga a un altro. Non basta quando l'operazione è fatta di più comandi — aprire uno
/// scontrino, mandare le righe, chiudere — perché fra un comando e il successivo
/// la corsia è libera e qualcun altro può entrare. Una sessione tiene la corsia
/// per tutta la durata del blocco.
///
/// - Important: Il dispositivo resta occupato finché il blocco non finisce,
///   diagnostica compresa. Tienilo corto: è il tempo in cui nessun altro può
///   parlare con quel dispositivo.
public extension HardwareHub {
    /// Esegue più comandi sulla stampante di un reparto, senza interruzioni.
    ///
    /// - Parameters:
    ///   - department: Chiave di routing della stampante.
    ///   - body: I comandi da mandare, in sequenza.
    /// - Returns: Ciò che restituisce il blocco.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se il reparto non è
    ///   configurato, oppure l'errore emesso dai comandi.
    func withPrintDevice<T: Sendable>(
        department: String,
        perform body: sending @escaping (any PrintDevice) async throws -> T
    ) async throws -> T {
        let device = try printDevice(department: department)
        return try await onLane(device.id) { try await body(device) }
    }

    /// Esegue più comandi sul terminale di pagamento, senza interruzioni.
    ///
    /// - Parameter body: I comandi da mandare, in sequenza.
    /// - Returns: Ciò che restituisce il blocco.
    func withPaymentDevice<T: Sendable>(
        perform body: sending @escaping (any PaymentDevice) async throws -> T
    ) async throws -> T {
        let device = try payment()
        return try await onLane(device.id) { try await body(device) }
    }

    /// Esegue più comandi sul display cliente, senza interruzioni.
    ///
    /// - Parameter body: I comandi da mandare, in sequenza.
    /// - Returns: Ciò che restituisce il blocco.
    func withCustomerDisplay<T: Sendable>(
        perform body: sending @escaping (any CustomerDisplayDevice) async throws -> T
    ) async throws -> T {
        let device = try customerDisplay()
        return try await onLane(device.id) { try await body(device) }
    }
}
