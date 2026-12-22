public import EMFiscalIT
public import EMHardwareKit

/// Un registratore telematico pilotato con il protocollo XON/XOFF, via rete.
///
/// ## Una strada a senso unico
///
/// La cassa manda i tasti e la RT li batte: se qualcosa va storto non lo dice.
/// L'unica prova è la riga di fine documento, da accendere sulla RT, oppure il
/// contatore dei documenti dove la RT risponde a una domanda. Quando la prova non
/// arriva il driver **non** dà lo scontrino per emesso né per rifiutato: solleva
/// `HardwareIssue.malformedResponse(_:)`, e una persona guarda la carta.
///
/// - Important: provato contro una RT simulata, **non** contro una vera.
public struct XonXoffFiscalDevice: FiscalDevice, CashDrawerDevice {
    /// La porta quando l'indirizzo non la dice.
    public static let defaultPort = 9100

    /// Il dialetto della marca.
    public let profile: XonXoffProfile
    let host: String
    let confirmationTimeout: Duration

    /// Crea il driver.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"`; 9100 se manca.
    ///   - profile: Il dialetto della marca.
    ///   - confirmationTimeout: Quanto aspettare la riga di fine documento.
    public init(host: String, profile: XonXoffProfile, confirmationTimeout: Duration = .seconds(20)) {
        self.host = host
        self.profile = profile
        self.confirmationTimeout = confirmationTimeout
    }

    /// Identificativo derivato dall'indirizzo.
    public var id: HardwareDeviceID { HardwareDeviceID("xonxoff-fiscal-\(host)") }
    /// L'indirizzo, nella forma che la diagnostica sa mostrare.
    public var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: host) }

    /// Vendita, rapporto X, dato del cliente e cassetto; la chiusura solo dove la
    /// RT la conferma. Il reso solo dove la RT dice il numero della chiusura, che
    /// serve a richiamare l'originale.
    public var capabilities: Set<HardwareCapability> {
        var known: Set<HardwareCapability> = [.fiscalSale, .fiscalInterimReport, .fiscalCustomerData, .cashDrawer]
        if confirmsDailyClose { known.insert(.fiscalDailyClose) }
        if profile.confirmation == .status { known.insert(.fiscalRefund) }
        return known
    }

    private var confirmsDailyClose: Bool {
        if case .endLine(dailyClose: false, _) = profile.confirmation { false } else { true }
    }

    /// Batte uno scontrino e aspetta la prova che è uscito.
    /// - Returns: L'esito con il numero del documento; dove la RT dice anche
    ///   quello della chiusura, nella forma `0042-0007`.
    /// - Throws: `HardwareIssue.malformedResponse(_:)` se la prova non arriva:
    ///   lo scontrino può essere uscito.
    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        let commands = try XonXoffCommands.receipt(receipt, profile: profile)
        switch profile.confirmation {
        case .endLine:
            let line = try await confirmed(commands)
            return FiscalOutcome(documentNumber: line.documentNumber, rawResponse: line.text)
        case .status:
            return try await counted { _ in commands }
        }
    }

    /// Emette un reso che richiama il documento originale, della stessa RT.
    /// - Throws: `HardwareIssue.rejected(code:message:)` se la RT non dice il
    ///   numero della chiusura; come ``receipt(_:)`` per il resto.
    public func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        guard profile.confirmation == .status else {
            throw HardwareIssue.rejected(code: "no-refund", message: "i resi vanno fatti dal registratore")
        }
        let profile = profile
        return try await counted { status in
            try XonXoffCommands.refund(refund, serialNumber: status.serialNumber, profile: profile)
        }
    }

    /// Esegue la chiusura giornaliera e aspetta la prova che è avvenuta.
    public func dailyClose() async throws {
        guard confirmsDailyClose else {
            throw HardwareIssue.rejected(code: "xonxoff-no-close",
                                         message: "questa RT non conferma la chiusura: va fatta dal registratore")
        }
        guard profile.confirmation == .status else {
            _ = try await confirmed([XonXoffCommands.clear, XonXoffCommands.dailyClose])
            return
        }
        let (before, after) = try await betweenStatuses { _ in [XonXoffCommands.dailyClose] }
        guard after.closeNumber != before.closeNumber else {
            throw HardwareIssue.malformedResponse("la RT non ha confermato la chiusura: guarda se è uscita")
        }
    }

    /// Stampa il rapporto X. La RT non lo conferma.
    public func interimReport() async throws {
        _ = try await converse([XonXoffCommands.clear, XonXoffCommands.interimReport], confirming: false)
    }

    /// Manda l'impulso al cassetto collegato alla RT.
    public func openDrawer() async throws {
        _ = try await converse([XonXoffCommands.openDrawer], confirming: false)
    }

    /// Chiede alla RT come sta; dove il dialetto non ha la domanda, prova solo il
    /// collegamento.
    public func status() async -> HardwareStatus {
        do {
            if profile.confirmation == .status {
                let status = try await withSession { try $0.status(within: $1) }
                return status.obstacle.map { .unavailable($0) } ?? .ready
            }
            _ = try await converse([], confirming: false)
            return .ready
        } catch let issue as HardwareIssue {
            return .unavailable(issue)
        } catch {
            return .unavailable(.unknown(String(describing: error)))
        }
    }

    private func confirmed(_ commands: [String]) async throws -> XonXoffConfirmation {
        guard let confirmation = try await converse(commands, confirming: true) else {
            throw HardwareIssue.malformedResponse(
                "la RT non ha confermato il documento: guarda se è uscito, e controlla che la riga di fine documento sia accesa"
            )
        }
        return confirmation
    }

    /// Un documento uscito è un contatore avanzato nella stessa giornata, senza
    /// niente rimasto aperto. Tutto il resto è un esito incerto.
    private func counted(
        _ commands: @escaping @Sendable (XonXoffStatus) throws -> [String]
    ) async throws -> FiscalOutcome {
        let (before, after) = try await betweenStatuses(commands)
        guard !after.isDocumentOpen, after.closeNumber == before.closeNumber,
              let last = Int(after.documentNumber), let previous = Int(before.documentNumber), last == previous + 1 else {
            throw HardwareIssue.malformedResponse(
                "la RT non ha confermato il documento (errore \(after.error)): guarda se è uscito"
            )
        }
        return FiscalOutcome(
            documentNumber: "\(after.closeNumber)-\(after.documentNumber)",
            zNumber: after.closeNumber, rawResponse: after.text
        )
    }

    /// Manda i comandi solo a una RT pronta, e dice com'era prima e dopo.
    private func betweenStatuses(
        _ commands: @escaping @Sendable (XonXoffStatus) throws -> [String]
    ) async throws -> (before: XonXoffStatus, after: XonXoffStatus) {
        try await withSession { session, timeout in
            try session.send(XonXoffCommands.clear)
            let before: XonXoffStatus
            do {
                before = try session.status(within: timeout)
            } catch HardwareIssue.malformedResponse {
                // Non è partito nessun documento: non è un esito incerto.
                throw HardwareIssue.rejected(code: "xonxoff-silent",
                                             message: "la RT non risponde: controlla che il protocollo sia acceso")
            }
            if let obstacle = before.obstacle { throw obstacle }
            for command in try commands(before) { try session.send(command) }
            return (before, try session.status(within: timeout))
        }
    }

    private func converse(_ commands: [String], confirming: Bool) async throws -> XonXoffConfirmation? {
        let acknowledging = if case .endLine(_, acknowledged: true) = profile.confirmation { true } else { false }
        return try await withSession { session, timeout in
            for command in commands { try session.send(command) }
            guard confirming else { return nil }
            return try session.confirmation(within: timeout, acknowledging: acknowledging)
        }
    }

    private func withSession<Value: Sendable>(
        _ body: @escaping @Sendable (inout XonXoffSession, Duration) throws -> Value
    ) async throws -> Value {
        let host = host, timeout = confirmationTimeout
        return try await DeviceSocket.run {
            let endpoint = HardwareEndpoint(hostAndPort: host)
            let socket: DeviceSocket
            do {
                socket = try DeviceSocket(
                    host: endpoint.host, port: endpoint.port ?? Self.defaultPort, timeout: .seconds(5)
                )
            } catch {
                throw HardwareIssue.notReachable(endpoint: host)
            }
            var session = XonXoffSession(link: socket, host: host, stall: timeout)
            return try body(&session, timeout)
        }
    }
}

/// Una connessione già aperta verso la RT.
protocol XonXoffLink {
    /// Manda tutti i byte. Se lancia, almeno l'ultimo non è partito.
    func send(_ bytes: [UInt8]) throws
    /// Aspetta dei byte fino a `deadline`: `nil` se il tempo è scaduto, un array
    /// vuoto se la RT ha chiuso.
    func receive(until deadline: ContinuousClock.Instant) throws -> [UInt8]?
}

extension DeviceSocket: XonXoffLink {}

/// Una conversazione che rispetta le pause chieste dalla RT.
struct XonXoffSession {
    static let xon: UInt8 = 0x11
    static let xoff: UInt8 = 0x13

    let link: any XonXoffLink
    let host: String
    /// Quanto sopportare una RT ferma su `XOFF`.
    let stall: Duration
    private var paused = false
    private var received: [UInt8] = []

    init(link: any XonXoffLink, host: String, stall: Duration) {
        self.link = link
        self.host = host
        self.stall = stall
    }

    /// Manda un comando quando la RT è disposta a riceverlo: quello che arriva
    /// dopo un `XOFF` può andare perso, e sarebbe una riga in meno.
    mutating func send(_ command: String) throws {
        _ = try read(until: .now)
        let end = ContinuousClock.now + stall
        while paused {
            guard try read(until: end) else {
                throw HardwareIssue.malformedResponse("la RT si è fermata a metà: controlla carta e display")
            }
        }
        do {
            try link.send(Array(command.utf8))
        } catch {
            throw HardwareIssue.notReachable(endpoint: host)
        }
    }

    mutating func confirmation(within timeout: Duration, acknowledging: Bool) throws -> XonXoffConfirmation? {
        let end = ContinuousClock.now + timeout
        while true {
            if let confirmation = XonXoffConfirmation(in: received) {
                if acknowledging { try? link.send([0x06]) }
                return confirmation
            }
            guard try read(until: end) else { return nil }
        }
    }

    /// Chiede lo stato. La RT risponde quando ha finito quello che sta facendo.
    mutating func status(within timeout: Duration) throws -> XonXoffStatus {
        received.removeAll()
        try send(XonXoffCommands.status)
        let end = ContinuousClock.now + timeout
        while true {
            if let status = XonXoffStatus(in: received) { return status }
            guard try read(until: end) else {
                throw HardwareIssue.malformedResponse("la RT non dice com'è andata: guarda se il documento è uscito")
            }
        }
    }

    /// Raccoglie quello che è arrivato; `false` se il tempo è finito o la RT ha
    /// chiuso.
    private mutating func read(until deadline: ContinuousClock.Instant) throws -> Bool {
        guard let bytes = try? link.receive(until: deadline), !bytes.isEmpty else { return false }
        for byte in bytes {
            switch byte {
            case Self.xoff: paused = true
            case Self.xon: paused = false
            default: received.append(byte)
            }
        }
        return true
    }
}
