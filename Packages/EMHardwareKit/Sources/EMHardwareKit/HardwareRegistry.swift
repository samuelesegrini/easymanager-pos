import Foundation

/// Lo stato di salute di un dispositivo, per il pannello di amministrazione.
///
/// Prodotto da ``HardwareRegistry/allHealth()`` interrogando ogni stampante
/// registrata: un guasto diventa un ``failing(_:)`` con un messaggio mostrabile,
/// non un'eccezione che interrompe il giro di controllo.
public enum DeviceHealth: Sendable, Equatable {
    /// Il dispositivo risponde ed è pronto.
    case ok
    /// Il dispositivo non risponde o segnala un problema; la stringa associata
    /// è il messaggio da mostrare all'operatore.
    case failing(String)
}

/// Il registro dei driver hardware attivi: risponde alla domanda "chi stampa questo?".
///
/// Un `HardwareRegistry` tiene le istanze dei driver già costruite e le indirizza
/// per reparto o per ruolo. Non sa quali marche esistano — riceve
/// implementazioni di ``ReceiptPrinter``, ``FiscalRegister`` e ``PaymentTerminal``
/// e le custodisce — quindi aggiungere un nuovo modello di dispositivo non tocca
/// questo tipo. È un `actor`: la registrazione e la lettura dei driver sono
/// serializzate, al sicuro dalle chiamate concorrenti della sala.
///
/// ```swift
/// let registry = HardwareRegistry()
/// await registry.registerPrinter(EpsonReceiptPrinter(host: "192.168.1.50"),
///                                department: "cucina")
/// let printer = try await registry.receiptPrinter(department: "cucina")
/// try await printer.print(job)
/// ```
public actor HardwareRegistry {
    private var printers: [String: any ReceiptPrinter] = [:]
    private var fiscal: (any FiscalRegister)?
    private var terminal: (any PaymentTerminal)?

    /// Crea un registro vuoto; i driver si aggiungono con i metodi `register…`.
    public init() {}

    /// Registra la stampante che serve un reparto (cucina, bar, pizzeria…).
    ///
    /// Registrare una seconda stampante per lo stesso reparto sostituisce la
    /// precedente.
    /// - Parameters:
    ///   - printer: Il driver di stampa, un'implementazione di ``ReceiptPrinter``.
    ///   - department: Il reparto di produzione servito da questa stampante.
    public func registerPrinter(_ printer: any ReceiptPrinter, department: String) {
        printers[department] = printer
    }

    /// Registra il registratore telematico usato per gli scontrini fiscali.
    /// - Parameter register: Il driver fiscale, un'implementazione di ``FiscalRegister``.
    public func registerFiscalRegister(_ register: any FiscalRegister) {
        fiscal = register
    }

    /// Registra il terminale di pagamento (POS) usato per gli incassi elettronici.
    /// - Parameter t: Il driver del terminale, un'implementazione di ``PaymentTerminal``.
    public func registerPaymentTerminal(_ t: any PaymentTerminal) {
        terminal = t
    }

    /// La stampante registrata per un reparto.
    /// - Parameter department: Il reparto di produzione di cui serve la stampante.
    /// - Returns: Il driver di stampa associato al reparto.
    /// - Throws: ``HardwareError/notReachable(host:)`` se nessuna stampante è
    ///   registrata per quel reparto — meglio un errore in faccia al cameriere
    ///   che una comanda evaporata.
    public func receiptPrinter(department: String) throws -> any ReceiptPrinter {
        guard let printer = printers[department] else {
            // Meglio un errore in faccia al cameriere che una comanda evaporata.
            throw HardwareError.notReachable(host: "nessuna stampante per il reparto \(department)")
        }
        return printer
    }

    /// Il registratore telematico configurato.
    /// - Returns: Il driver fiscale registrato.
    /// - Throws: ``HardwareError/notReachable(host:)`` se nessun registratore è
    ///   stato registrato.
    public func fiscalRegister() throws -> any FiscalRegister {
        guard let fiscal else {
            throw HardwareError.notReachable(host: "nessun registratore fiscale configurato")
        }
        return fiscal
    }

    /// Il terminale di pagamento configurato.
    /// - Returns: Il driver del POS registrato.
    /// - Throws: ``HardwareError/notReachable(host:)`` se nessun terminale è
    ///   stato registrato.
    public func paymentTerminal() throws -> any PaymentTerminal {
        guard let terminal else {
            throw HardwareError.notReachable(host: "nessun POS configurato")
        }
        return terminal
    }

    /// Lo stato di tutte le stampanti registrate, per il pannello admin.
    ///
    /// Non solleva errori: un dispositivo rotto deve comparire nell'elenco come
    /// ``DeviceHealth/failing(_:)``, non interrompere il giro di controllo degli
    /// altri.
    /// - Returns: Un dizionario reparto → ``DeviceHealth``, una voce per stampante.
    public func allHealth() async -> [String: DeviceHealth] {
        var result: [String: DeviceHealth] = [:]
        for (department, printer) in printers {
            do {
                try await printer.checkHealth()
                result[department] = .ok
            } catch let error as HardwareError {
                result[department] = .failing(error.displayMessage)
            } catch {
                result[department] = .failing(error.localizedDescription)
            }
        }
        return result
    }
}
