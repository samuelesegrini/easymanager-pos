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

    /// Richiede un pagamento elettronico al terminale principale.
    ///
    /// - Parameter amount: Importo da incassare.
    /// - Returns: Esito del terminale di pagamento.
    func pay(_ amount: Money) async throws -> PaymentOutcome {
        let device = try payment()
        return try await onLane(device.id) { try await device.pay(amount) }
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
