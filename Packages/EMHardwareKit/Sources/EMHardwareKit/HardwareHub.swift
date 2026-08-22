import Foundation

/// Actor centrale per routing, serializzazione e diagnostica dei dispositivi hardware.
///
/// `HardwareHub` è l'unico contenitore mutabile del package. Registra driver
/// `Sendable`, li instrada per ruolo e chiave, serializza i comandi **per
/// dispositivo** (vedi `DeviceLane`) e calcola diagnostica concorrente con
/// task strutturati. Non è `@MainActor`: le operazioni hardware devono poter
/// proseguire fuori dal main thread e tornare alla UI solo quando il chiamante
/// aggiorna stato visibile.
///
/// ## Cosa l'hub non fa
///
/// Non riprova. Un `notReachable` dopo un POST a una RT **non dice** se il
/// documento è stato battuto o no: riprovare è il modo in cui si emette due
/// volte lo stesso scontrino. La ripetizione, quando ha senso, è una decisione
/// di chi sa cosa si stava stampando — non di chi tiene il filo.
public actor HardwareHub {
    /// Dove instradare una richiesta: un ruolo, più l'eventuale chiave di reparto.
    private struct Route: Sendable, Hashable {
        var role: HardwareRole
        var key: String?
    }

    private struct Registration: Sendable {
        var device: any HardwareDevice
        var key: String?
    }

    private var registrations: [HardwareDeviceID: Registration] = [:]
    private var routes: [Route: HardwareDeviceID] = [:]
    private var lanes: [HardwareDeviceID: DeviceLane] = [:]
    private var statusCache: [HardwareDeviceID: (status: HardwareStatus, at: ContinuousClock.Instant)] = [:]

    /// Per quanto tempo un ``HardwareStatus`` osservato resta valido.
    public let statusCacheDuration: Duration

    /// Crea un hub vuoto pronto per ricevere i driver della postazione.
    ///
    /// - Parameter statusCacheDuration: Finestra entro cui ``status(of:refreshing:)``
    ///   riusa l'ultima osservazione invece di reinterrogare il dispositivo.
    ///   Serve perché una RT risponde in secondi e la readiness si ricalcola a
    ///   ogni tocco: senza cache, aprire una schermata di cassa manderebbe
    ///   quattro richieste di rete a dispositivi lenti. `.zero` la disattiva.
    public init(statusCacheDuration: Duration = .seconds(2)) {
        self.statusCacheDuration = statusCacheDuration
    }

    // MARK: - Registrazione

    /// Registra un dispositivo e lo instrada per ruolo e chiave.
    ///
    /// - Parameters:
    ///   - device: Driver da registrare.
    ///   - key: Chiave di routing, per esempio il reparto di una stampante.
    /// - Throws: ``HardwareIssue/duplicateDeviceID(_:)`` se un **altro**
    ///   dispositivo ha già dichiarato lo stesso ``HardwareDevice/id``.
    ///   Registrare di nuovo lo stesso identificativo lo **sostituisce**: è come
    ///   si ricarica la configurazione senza spegnere l'app.
    public func register(_ device: any HardwareDevice, key: String? = nil) throws {
        let id = device.id
        let route = Route(role: device.role, key: key)

        if let existing = routes[route], existing != id, registrations[existing] != nil {
            // Il reparto cambia dispositivo: la vecchia registrazione se ne va
            // con la sua corsia e la sua cache.
            forget(existing)
        }
        if let occupant = registrations[id], occupant.key != key {
            throw HardwareIssue.duplicateDeviceID(id)
        }

        registrations[id] = Registration(device: device, key: key)
        routes[route] = id
        statusCache[id] = nil
    }

    /// Registra o sostituisce la stampante di produzione di un reparto.
    ///
    /// - Parameters:
    ///   - device: Driver della stampante.
    ///   - department: Chiave di routing, per esempio `"cucina"` o `"bar"`.
    /// - Throws: ``HardwareIssue/duplicateDeviceID(_:)`` se l'identificativo è già preso.
    public func registerPrintDevice(_ device: any PrintDevice, department: String) throws {
        try register(device, key: department)
    }

    /// Registra o sostituisce il terminale di pagamento principale della postazione.
    /// - Throws: ``HardwareIssue/duplicateDeviceID(_:)`` se l'identificativo è già preso.
    public func registerPaymentDevice(_ device: any PaymentDevice) throws {
        try register(device)
    }

    /// Registra o sostituisce la sorgente scanner principale della postazione.
    /// - Throws: ``HardwareIssue/duplicateDeviceID(_:)`` se l'identificativo è già preso.
    public func registerScanDevice(_ device: any ScanDevice) throws {
        try register(device)
    }

    /// Registra o sostituisce il display cliente della postazione.
    /// - Throws: ``HardwareIssue/duplicateDeviceID(_:)`` se l'identificativo è già preso.
    public func registerCustomerDisplay(_ device: any CustomerDisplayDevice) throws {
        try register(device)
    }

    /// Dimentica un dispositivo, la sua corsia e il suo stato osservato.
    public func forget(_ id: HardwareDeviceID) {
        registrations[id] = nil
        lanes[id] = nil
        statusCache[id] = nil
        for (route, registered) in routes where registered == id {
            routes[route] = nil
        }
    }

    // MARK: - Accessori

    /// Restituisce la stampante configurata per un reparto.
    ///
    /// - Parameter department: Chiave registrata con ``registerPrintDevice(_:department:)``.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se il reparto non è configurato.
    public func printDevice(department: String) throws -> any PrintDevice {
        try device(role: .productionPrint, key: department)
    }

    /// Restituisce il terminale di pagamento principale.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se non è stato registrato.
    public func payment() throws -> any PaymentDevice {
        try device(role: .payment, key: nil)
    }

    /// Restituisce la sorgente scanner principale.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se non è stata registrata.
    public func scanner() throws -> any ScanDevice {
        try device(role: .scan, key: nil)
    }

    /// Restituisce il display cliente della postazione.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se non è stato registrato.
    public func customerDisplay() throws -> any CustomerDisplayDevice {
        try device(role: .customerDisplay, key: nil)
    }

    /// I dispositivi registrati, per la diagnostica e per chi compone la postazione.
    public var registeredDeviceIDs: [HardwareDeviceID] {
        registrations.keys.sorted { $0.rawValue < $1.rawValue }
    }

    /// Il dispositivo registrato per un ruolo e una chiave, tipizzato dal chiamante.
    ///
    /// Pubblica per la stessa ragione di ``onLane(_:_:)``: un pacchetto che
    /// aggiunge una categoria di dispositivi deve poter scrivere il proprio
    /// accessore tipizzato.
    ///
    /// - Parameters:
    ///   - role: Ruolo cercato.
    ///   - key: Chiave di routing, se il ruolo ne usa una.
    /// - Returns: Il driver, già nel contratto stretto richiesto.
    /// - Throws: ``HardwareIssue/missingDevice(role:key:)`` se non c'è, o se c'è
    ///   ma non soddisfa il contratto richiesto.
    public func device<Device>(role: HardwareRole, key: String? = nil) throws -> Device {
        guard let id = routes[Route(role: role, key: key)],
              let registration = registrations[id],
              let typed = registration.device as? Device
        else {
            throw HardwareIssue.missingDevice(role: role, key: key)
        }
        return typed
    }

    // MARK: - Corsie

    /// Esegue un comando sulla corsia seriale del dispositivo.
    ///
    /// Due comandi allo stesso dispositivo non si sovrappongono mai; comandi a
    /// dispositivi diversi restano paralleli.
    ///
    /// È pubblica perché è il punto d'estensione del kit: un pacchetto che
    /// aggiunge una categoria di dispositivi — `EMFiscalIT` con i registratori
    /// telematici, domani una bilancia o un cassetto — ci fa passare i propri
    /// comandi e ottiene la stessa garanzia di serializzazione senza dover
    /// vivere dentro questo modulo. Chi prende un driver con un accessore e lo
    /// usa direttamente **salta la corsia**: passa di qui.
    ///
    /// - Parameters:
    ///   - id: Dispositivo su cui serializzare.
    ///   - body: Il comando da eseguire.
    /// - Returns: Ciò che restituisce il comando.
    /// - Throws: L'errore del comando, invariato.
    public func onLane<T: Sendable>(_ id: HardwareDeviceID, _ body: sending @escaping () async throws -> T) async throws -> T {
        let lane = lanes[id] ?? {
            let lane = DeviceLane()
            lanes[id] = lane
            return lane
        }()
        // La cache dello stato non sopravvive a un comando: dopo una stampa il
        // rotolo può essere finito, e un «pronto» di due secondi fa mentirebbe.
        statusCache[id] = nil
        return try await lane.run(body)
    }

    // MARK: - Stato

    /// Lo stato osservato di un dispositivo, riusando l'ultima osservazione se recente.
    ///
    /// - Parameters:
    ///   - id: Dispositivo da interrogare.
    ///   - refreshing: `true` per ignorare la cache e reinterrogare comunque.
    /// - Returns: Lo stato, o ``HardwareStatus/unavailable(_:)`` se l'identificativo
    ///   non è registrato.
    public func status(of id: HardwareDeviceID, refreshing: Bool = false) async -> HardwareStatus {
        guard let registration = registrations[id] else {
            return .unavailable(.deviceNotRegistered(id))
        }
        if !refreshing, statusCacheDuration > .zero,
           let cached = statusCache[id],
           cached.at.duration(to: .now) < statusCacheDuration {
            return cached.status
        }
        let device = registration.device
        let status = try? await onLane(id) { await device.status() }
        let observed = status ?? .unavailable(.unknown("il dispositivo non ha risposto"))
        statusCache[id] = (observed, .now)
        return observed
    }

    /// Calcola uno snapshot diagnostico completo dei dispositivi registrati.
    ///
    /// Le chiamate a ``HardwareDevice/status()`` vengono eseguite in parallelo con
    /// un task group, una per dispositivo, ciascuna sulla propria corsia: due
    /// stampanti si interrogano insieme, la stessa stampante mai due volte. Il
    /// risultato è ordinato in modo stabile per ruolo e chiave, così test e UI non
    /// dipendono dall'ordine di completamento.
    ///
    /// - Parameter refreshing: `true` (default) per interrogare davvero i
    ///   dispositivi; `false` per accettare le osservazioni ancora in cache.
    /// - Returns: Snapshot con data, capability, endpoint e stato osservato.
    public func diagnosticSnapshot(refreshing: Bool = true) async -> HardwareDiagnosticSnapshot {
        let registered = registrations
        let entries = await withTaskGroup(of: HardwareDiagnosticEntry.self) { group in
            for (id, registration) in registered {
                group.addTask {
                    let status = await self.status(of: id, refreshing: refreshing)
                    return HardwareDiagnosticEntry(
                        id: id,
                        role: registration.device.role,
                        key: registration.key,
                        endpoint: registration.device.endpoint,
                        capabilities: registration.device.capabilities,
                        status: status
                    )
                }
            }
            var collected: [HardwareDiagnosticEntry] = []
            collected.reserveCapacity(registered.count)
            for await entry in group { collected.append(entry) }
            return collected
        }

        return HardwareDiagnosticSnapshot(
            entries: entries.sorted { lhs, rhs in
                if lhs.role.rawValue == rhs.role.rawValue {
                    return (lhs.key ?? lhs.id.rawValue) < (rhs.key ?? rhs.id.rawValue)
                }
                return lhs.role.rawValue < rhs.role.rawValue
            }
        )
    }
}
