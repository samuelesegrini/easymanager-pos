import EMFiscalIT
import EMHardwareKit
import EMMoney
import Foundation

/// I comandi XON/XOFF: dati seguiti da una lettera, come i tasti della cassa.
enum XonXoffCommands {
    /// Azzera quello che era rimasto a metà sul tastierino.
    static let clear = "K"
    static let dailyClose = "1F"
    static let interimReport = "1f"
    static let openDrawer = "a"

    /// I comandi di uno scontrino, in ordine.
    /// - Throws: `HardwareIssue.rejected(code:message:)` se il dialetto non sa
    ///   scrivere qualcosa. Lo si scopre **prima** di mandare la prima riga: la
    ///   RT non ha modo di dire che un comando non le è piaciuto.
    static func receipt(_ receipt: FiscalReceipt, profile: XonXoffProfile) throws(HardwareIssue) -> [String] {
        guard receipt.reference == nil else {
            throw .rejected(code: "xonxoff-no-settlement",
                            message: "il saldo di un non riscosso non è supportato su questa RT")
        }
        var commands = [clear]
        for line in receipt.lines { commands.append(try item(line, profile)) }
        if let customer = receipt.customer { commands.append(try self.customer(customer, profile)) }
        for payment in receipt.payments {
            guard let code = profile.fiscal.paymentCode(for: payment.method) else {
                throw .rejected(code: "payment-not-configured",
                                message: "pagamento \(payment.method.rawValue) non previsto dal profilo della RT")
            }
            commands.append("\(payment.amount.cents)H\(code.type)T")
        }
        return commands
    }

    private static func item(_ line: FiscalReceipt.Line, _ profile: XonXoffProfile) throws(HardwareIssue) -> String {
        if line.total < .zero {
            guard profile.discountsOnDepartment else {
                throw .rejected(code: "xonxoff-no-discount",
                                message: "gli sconti non sono supportati su questa RT")
            }
            return "\(-line.total.cents)H\(line.department)r3M"
        }
        let quantity = line.quantity == 1 ? "" : "\(line.quantity)*"
        return "\"\(description(line.description, profile))\"\(quantity)\(line.unitPrice.cents)H\(line.department)R"
    }

    private static func customer(
        _ customer: FiscalCustomerData, _ profile: XonXoffProfile
    ) throws(HardwareIssue) -> String {
        let code: String
        switch customer {
        case .lottery(let value):
            guard profile.acceptsLottery else {
                throw .rejected(code: "xonxoff-no-lottery",
                                message: "il codice lotteria non è supportato su questa RT")
            }
            code = value
        case .taxCode(let value), .vatNumber(let value):
            code = value
        }
        guard code.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }) else {
            throw .rejected(code: "xonxoff-customer", message: "il codice del cliente non è valido")
        }
        return "\"\(code)\"@39F"
    }

    /// Le virgolette chiudono la descrizione, e quel che segue diventerebbe un
    /// comando: si scrivono come apostrofi. Il resto si riduce ad ASCII.
    private static func description(_ text: String, _ profile: XonXoffProfile) -> String {
        let plain = text.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "\"", with: "'")
            .replacingOccurrences(of: "’", with: "'")
        let clean = plain.unicodeScalars
            .map { (0x20...0x7E).contains($0.value) ? String($0) : ($0.properties.isWhitespace ? " " : "?") }
            .joined()
            .split(separator: " ").joined(separator: " ")
        return String((clean.isEmpty ? "-" : clean).prefix(profile.maxDescription))
    }
}

/// La riga che la RT manda a documento chiuso: `STX`, data, ora, numero,
/// controllo, `ETX`.
///
/// Il calcolo del controllo non è pubblicato: si scartano le sue due posizioni
/// senza verificarlo.
struct XonXoffConfirmation: Equatable {
    static let stx: UInt8 = 0x02
    static let etx: UInt8 = 0x03

    let text: String
    let documentNumber: String

    /// La prima conferma completa fra i byte arrivati.
    init?(in bytes: [UInt8]) {
        guard let start = bytes.firstIndex(of: Self.stx),
              let end = bytes[start...].firstIndex(of: Self.etx), end - start > 3 else { return nil }
        let line = String(decoding: bytes[(start + 1)..<(end - 2)], as: UTF8.self)
        guard let match = line.firstMatch(of: /\d{2}-\d{2}-\d{4}\s+\d{2}:\d{2}\s+(?:SC\.)?\s*(\d+)\s*$/) else {
            return nil
        }
        text = line
        documentNumber = String(match.1)
    }
}
