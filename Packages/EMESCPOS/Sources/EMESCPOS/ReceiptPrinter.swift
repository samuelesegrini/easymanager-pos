public import EMHardwareKit

/// Una stampante termica ESC/POS o Star, di qualunque marca.
///
/// Stampa comande e preconti e apre il cassetto. Quello che cambia fra i modelli
/// sta nel ``ReceiptPrinterProfile``, il filo nel ``PrinterConnection``.
///
/// ## Che cosa si sa di una stampa
///
/// Prima di stampare si chiede alla stampante se ha carta, e dopo se è ancora
/// lì. Una stampante che risponde alla prima domanda e tace alla seconda si
/// considera persa: una comanda ristampata si butta, una comanda sparita la
/// scopre il cliente. Molte stampanti economiche non rispondono mai: di quelle
/// si sa solo che hanno ricevuto i byte.
public struct ReceiptPrinter: PrintDevice, CashDrawerDevice {
    /// Il linguaggio, la larghezza e i caratteri della stampante.
    public let profile: ReceiptPrinterProfile
    private let connection: any PrinterConnection
    private let statusTimeout: Duration

    /// Crea il driver di una stampante di rete.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"`; 9100 se manca.
    ///   - profile: Che cosa cambia in questo modello.
    public init(host: String, profile: ReceiptPrinterProfile = ReceiptPrinterProfile()) {
        self.init(connection: TCPPrinterConnection(host: host), profile: profile)
    }

    /// Crea il driver di una stampante su un collegamento qualsiasi.
    /// - Parameters:
    ///   - connection: Il filo che porta i byte.
    ///   - profile: Che cosa cambia in questo modello.
    ///   - statusTimeout: Quanto aspettare la risposta a una domanda sullo stato.
    public init(
        connection: any PrinterConnection,
        profile: ReceiptPrinterProfile = ReceiptPrinterProfile(),
        statusTimeout: Duration = .seconds(1)
    ) {
        self.connection = connection
        self.profile = profile
        self.statusTimeout = statusTimeout
    }

    /// Identificativo derivato dall'indirizzo.
    public var id: HardwareDeviceID { HardwareDeviceID("receipt-printer-\(connection.identifier)") }
    /// L'indirizzo di rete, se ne ha uno.
    public var endpoint: HardwareEndpoint? { connection.endpoint }
    /// Stampa, e apre il cassetto se ce n'è uno collegato.
    public var capabilities: Set<HardwareCapability> { [.printDocument, .cashDrawer] }

    /// Stampa un documento.
    /// - Throws: Un `HardwareIssue` se la stampante non è raggiungibile, non ha
    ///   carta, ha il coperchio aperto o smette di rispondere durante la stampa.
    public func print(_ document: PrintDocument) async throws {
        let before = try await query()
        if let issue = before.issue { throw issue }
        _ = try await connection.send(
            ReceiptEncoder(profile: profile).document(document), replyLength: 0, timeout: .zero
        )
        guard before != .silent else { return }
        let after = try await query()
        if let issue = after.issue { throw issue }
        guard after != .silent else {
            throw HardwareIssue.notReachable(endpoint: connection.identifier)
        }
    }

    /// Manda l'impulso al cassetto collegato alla stampante.
    /// - Throws: `HardwareIssue.notReachable(endpoint:)` se l'impulso non parte.
    public func openDrawer() async throws {
        _ = try await connection.send(
            ReceiptEncoder(profile: profile).drawerPulse, replyLength: 0, timeout: .zero
        )
    }

    /// Interroga la stampante senza consumare carta.
    ///
    /// - Returns: `.ready` se accetta il collegamento e non segnala problemi. Una
    ///   stampante che non sa parlare del suo stato è pronta per quel che se ne
    ///   può sapere: risponde all'indirizzo.
    public func status() async -> HardwareStatus {
        do {
            return try await query().issue.map(HardwareStatus.degraded) ?? .ready
        } catch let issue as HardwareIssue {
            return .unavailable(issue)
        } catch {
            return .unavailable(.unknown(String(describing: error)))
        }
    }

    private func query() async throws -> ReceiptPrinterStatus {
        let question = ReceiptPrinterStatus.query(profile.language)
        return ReceiptPrinterStatus(
            reply: try await connection.send(
                question.bytes, replyLength: question.replyLength, timeout: statusTimeout
            ),
            language: profile.language
        )
    }
}

/// Quello che la stampante dice di sé.
enum ReceiptPrinterStatus: Equatable {
    case ready
    case paperOut
    case coverOpen
    /// Non ha risposto, o ha risposto qualcosa che non è uno stato.
    case silent

    var issue: HardwareIssue? {
        switch self {
        case .ready, .silent: nil
        case .paperOut: .paperOut
        case .coverOpen: .coverOpen
        }
    }

    static func query(_ language: ReceiptPrinterLanguage) -> (bytes: [UInt8], replyLength: Int) {
        switch language {
        // `DLE EOT 2` e `DLE EOT 4`: perché è ferma, e il sensore della carta.
        // Sono comandi immediati: rispondono anche con la carta finita.
        case .escPOS: ([0x10, 0x04, 0x02, 0x10, 0x04, 0x04], 2)
        case .star: ([0x1B, 0x06, 0x01], 7)
        }
    }

    init(reply: [UInt8], language: ReceiptPrinterLanguage) {
        switch language {
        case .escPOS:
            // Un byte di stato ha i bit 1 e 4 accesi, 0 e 7 spenti.
            let states = reply.filter { $0 & 0x93 == 0x12 }
            guard states.count >= 2 else { self = .silent; return }
            if states[0] & 0x04 != 0 {
                self = .coverOpen
            } else if states[0] & 0x20 != 0 || states[1] & 0x60 == 0x60 {
                self = .paperOut
            } else {
                self = .ready
            }
        case .star:
            // Il primo byte ha il bit 0 acceso e il bit 4 spento.
            guard reply.count >= 7, reply[0] & 0x11 == 0x01 else { self = .silent; return }
            if reply[2] & 0x20 != 0 {
                self = .coverOpen
            } else if reply[5] & 0x08 != 0 {
                self = .paperOut
            } else {
                self = .ready
            }
        }
    }
}
