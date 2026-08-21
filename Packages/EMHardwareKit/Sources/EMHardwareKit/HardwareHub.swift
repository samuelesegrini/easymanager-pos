public import Foundation

private struct RegisteredDevice: Sendable {
    var key: String?
    var device: any HardwareDevice
}

/// Actor centrale per routing, discovery e diagnostica dei dispositivi hardware.
///
/// `HardwareHub` e' l'unico contenitore mutabile del package. Registra driver `Sendable`,
/// li restituisce tramite contratti stretti e calcola diagnostica concorrente con task
/// strutturati. Non e' `@MainActor`: le operazioni hardware devono poter proseguire fuori
/// dal main thread e tornare alla UI solo quando il chiamante aggiorna stato visibile.
public actor HardwareHub {
    private var printDevices: [String: any PrintDevice] = [:]
    private var fiscalDevice: (any FiscalDevice)?
    private var paymentDevice: (any PaymentDevice)?
    private var scanDevice: (any ScanDevice)?
    private var additionalDevices: [RegisteredDevice] = []

    /// Crea un hub vuoto pronto per ricevere i driver della postazione.
    public init() {}

    /// Registra o sostituisce la stampante di produzione di un reparto.
    ///
    /// - Parameters:
    ///   - device: Driver della stampante.
    ///   - department: Chiave di routing, per esempio `"kitchen"` o `"bar"`.
    public func registerPrintDevice(_ device: any PrintDevice, department: String) {
        printDevices[department] = device
    }

    /// Registra o sostituisce il dispositivo fiscale principale della postazione.
    public func registerFiscalDevice(_ device: any FiscalDevice) {
        fiscalDevice = device
    }

    /// Registra o sostituisce il terminale di pagamento principale della postazione.
    public func registerPaymentDevice(_ device: any PaymentDevice) {
        paymentDevice = device
    }

    /// Registra o sostituisce la sorgente scanner principale della postazione.
    public func registerScanDevice(_ device: any ScanDevice) {
        scanDevice = device
    }

    /// Registra un dispositivo aggiuntivo non raggiunto dagli accessor specializzati.
    ///
    /// Usa questo metodo per display cliente, dispositivi sperimentali o diagnostica di
    /// periferiche che non partecipano ancora a un flusso operativo specifico.
    ///
    /// - Parameters:
    ///   - device: Driver generico da includere negli snapshot.
    ///   - key: Chiave opzionale da mostrare in diagnostica.
    public func registerDevice(_ device: any HardwareDevice, key: String? = nil) {
        additionalDevices.append(RegisteredDevice(key: key, device: device))
    }

    /// Restituisce la stampante configurata per un reparto.
    ///
    /// - Parameter department: Chiave di routing registrata con ``registerPrintDevice(_:department:)``.
    /// - Returns: Il driver della stampante di produzione.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se il reparto non e' configurato.
    public func printDevice(department: String) throws -> any PrintDevice {
        guard let device = printDevices[department] else {
            throw HardwareIssue.missingDevice(role: .productionPrint, key: department)
        }
        return device
    }

    /// Restituisce il dispositivo fiscale principale.
    ///
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se non e' stato registrato.
    public func fiscal() throws -> any FiscalDevice {
        guard let fiscalDevice else {
            throw HardwareIssue.missingDevice(role: .fiscal, key: nil)
        }
        return fiscalDevice
    }

    /// Restituisce il terminale di pagamento principale.
    ///
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se non e' stato registrato.
    public func payment() throws -> any PaymentDevice {
        guard let paymentDevice else {
            throw HardwareIssue.missingDevice(role: .payment, key: nil)
        }
        return paymentDevice
    }

    /// Restituisce la sorgente scanner principale.
    ///
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se non e' stata registrata.
    public func scanner() throws -> any ScanDevice {
        guard let scanDevice else {
            throw HardwareIssue.missingDevice(role: .scan, key: nil)
        }
        return scanDevice
    }

    /// Calcola uno snapshot diagnostico completo dei dispositivi registrati.
    ///
    /// Le chiamate a ``HardwareDevice/status()`` vengono eseguite in parallelo con un
    /// task group. Il risultato e' ordinato in modo stabile per ruolo e chiave, cosi'
    /// test e UI non dipendono dall'ordine di completamento delle richieste hardware.
    ///
    /// - Returns: Snapshot con data, capability, endpoint e stato osservato.
    public func diagnosticSnapshot() async -> HardwareDiagnosticSnapshot {
        let devices = registeredDevicesSnapshot()
        let entries = await withTaskGroup(of: HardwareDiagnosticEntry.self) { group in
            for registered in devices {
                group.addTask {
                    let status = await registered.device.status()
                    return HardwareDiagnosticEntry(
                        id: registered.device.id,
                        role: registered.device.role,
                        key: registered.key,
                        endpoint: registered.device.endpoint,
                        capabilities: registered.device.capabilities,
                        status: status
                    )
                }
            }

            var entries: [HardwareDiagnosticEntry] = []
            for await entry in group {
                entries.append(entry)
            }
            return entries.sorted { lhs, rhs in
                if lhs.role.rawValue == rhs.role.rawValue {
                    return (lhs.key ?? lhs.id.rawValue) < (rhs.key ?? rhs.id.rawValue)
                }
                return lhs.role.rawValue < rhs.role.rawValue
            }
        }
        return HardwareDiagnosticSnapshot(entries: entries)
    }

    /// Controlla la salute delle sole stampanti di produzione registrate.
    ///
    /// Questo metodo mantiene compatibile la superficie admin che storicamente mostrava
    /// una mappa reparto-stato. Per diagnostica completa usa ``diagnosticSnapshot()``.
    ///
    /// - Returns: Mappa stabile da reparto a stato sintetico.
    public func allHealth() async -> [String: DeviceHealth] {
        let printers = printDevices
        return await withTaskGroup(of: (String, DeviceHealth).self) { group in
            for (department, printer) in printers {
                group.addTask {
                    do {
                        try await printer.checkHealth()
                        return (department, .ok)
                    } catch let issue as HardwareIssue {
                        return (department, .failing(issue.displayMessage))
                    } catch {
                        return (department, .failing(error.localizedDescription))
                    }
                }
            }

            var result: [String: DeviceHealth] = [:]
            for await (department, health) in group {
                result[department] = health
            }
            return result
        }
    }

    private func registeredDevicesSnapshot() -> [RegisteredDevice] {
        var devices = additionalDevices
        devices += printDevices.map { RegisteredDevice(key: $0.key, device: $0.value) }
        if let fiscalDevice { devices.append(RegisteredDevice(key: nil, device: fiscalDevice)) }
        if let paymentDevice { devices.append(RegisteredDevice(key: nil, device: paymentDevice)) }
        if let scanDevice { devices.append(RegisteredDevice(key: nil, device: scanDevice)) }
        return devices
    }
}
