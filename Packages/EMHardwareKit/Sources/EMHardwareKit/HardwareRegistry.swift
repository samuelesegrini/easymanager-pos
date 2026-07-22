import Foundation

public enum DeviceHealth: Sendable, Equatable {
    case ok
    case failing(String)
}

/// Tiene i driver istanziati e risponde alla domanda "chi stampa questo?".
/// Non sa quali marche esistano: le riceve già costruite.
public actor HardwareRegistry {
    private var printers: [String: any ReceiptPrinter] = [:]
    private var fiscal: (any FiscalRegister)?
    private var terminal: (any PaymentTerminal)?

    public init() {}

    public func registerPrinter(_ printer: any ReceiptPrinter, department: String) {
        printers[department] = printer
    }

    public func registerFiscalRegister(_ register: any FiscalRegister) {
        fiscal = register
    }

    public func registerPaymentTerminal(_ t: any PaymentTerminal) {
        terminal = t
    }

    public func receiptPrinter(department: String) throws -> any ReceiptPrinter {
        guard let printer = printers[department] else {
            // Meglio un errore in faccia al cameriere che una comanda evaporata.
            throw HardwareError.notReachable(host: "nessuna stampante per il reparto \(department)")
        }
        return printer
    }

    public func fiscalRegister() throws -> any FiscalRegister {
        guard let fiscal else {
            throw HardwareError.notReachable(host: "nessun registratore fiscale configurato")
        }
        return fiscal
    }

    public func paymentTerminal() throws -> any PaymentTerminal {
        guard let terminal else {
            throw HardwareError.notReachable(host: "nessun POS configurato")
        }
        return terminal
    }

    /// Stato di tutte le stampanti, per il pannello admin. Non solleva: un
    /// dispositivo rotto deve comparire nell'elenco, non interrompere il giro.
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
