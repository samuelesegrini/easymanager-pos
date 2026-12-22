public import EMFiscalIT
public import EMHardwareKit

/// Un registratore telematico pilotato con il protocollo XON/XOFF, via rete.
///
/// ## Una strada a senso unico
///
/// La cassa manda i tasti e la RT li batte: se qualcosa va storto non lo dice.
/// L'unica prova è la riga di fine documento, da accendere sulla RT. Quando non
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
    /// RT la conferma. Il reso no: vuole il numero della chiusura, che la riga di
    /// fine documento non riporta.
    public var capabilities: Set<HardwareCapability> {
        var known: Set<HardwareCapability> = [.fiscalSale, .fiscalInterimReport, .fiscalCustomerData, .cashDrawer]
        if profile.confirmsDailyClose { known.insert(.fiscalDailyClose) }
        return known
    }

    /// Batte uno scontrino e aspetta che la RT lo confermi.
    /// - Returns: L'esito con il numero del documento, senza quello della chiusura.
    /// - Throws: `HardwareIssue.malformedResponse(_:)` se la conferma non arriva:
    ///   lo scontrino può essere uscito.
    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        let confirmation = try await confirmed(XonXoffCommands.receipt(receipt, profile: profile))
        return FiscalOutcome(documentNumber: confirmation.documentNumber, rawResponse: confirmation.text)
    }

    /// Esegue la chiusura giornaliera e aspetta la conferma.
    public func dailyClose() async throws {
        guard profile.confirmsDailyClose else {
            throw HardwareIssue.rejected(code: "xonxoff-no-close",
                                         message: "questa RT non conferma la chiusura: va fatta dal registratore")
        }
        _ = try await confirmed([XonXoffCommands.clear, XonXoffCommands.dailyClose])
    }

    /// Stampa il rapporto X. La RT non lo conferma.
    public func interimReport() async throws {
        _ = try await converse([XonXoffCommands.clear, XonXoffCommands.interimReport], confirming: false)
    }

    /// Manda l'impulso al cassetto collegato alla RT.
    public func openDrawer() async throws {
        _ = try await converse([XonXoffCommands.openDrawer], confirming: false)
    }

    /// Prova solo il collegamento: il protocollo non ha una domanda sullo stato.
    public func status() async -> HardwareStatus {
        do {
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

    private func converse(_ commands: [String], confirming: Bool) async throws -> XonXoffConfirmation? {
        let host = host, profile = profile, timeout = confirmationTimeout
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
            for command in commands { try session.send(command) }
            guard confirming else { return nil }
            return try session.confirmation(within: timeout, acknowledging: profile.wantsAcknowledgement)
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
