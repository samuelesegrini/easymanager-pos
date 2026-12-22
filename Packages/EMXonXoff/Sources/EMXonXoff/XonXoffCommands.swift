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
    static let status = "2X"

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
        commands += try items(receipt.lines, profile)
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

    /// I comandi di un reso: il richiamo dell'originale, le righe e il rimborso
    /// in contanti, come nell'esempio della specifica DTR.
    /// - Parameter serialNumber: La matricola della RT, che è anche quella che ha
    ///   emesso l'originale: un documento di un'altra cassa la RT lo rifiuta.
    static func refund(
        _ refund: FiscalRefund, serialNumber: String, profile: XonXoffProfile
    ) throws(HardwareIssue) -> [String] {
        let number = refund.originalDocumentNumber.split(separator: "-", omittingEmptySubsequences: false)
        guard number.count == 2,
              number.allSatisfy({ (1...4).contains($0.count) && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            throw .rejected(code: "xonxoff-document-number",
                            message: "il numero dell'originale va scritto come sullo scontrino, per esempio 0042-0007")
        }
        let padded = number.map { String(repeating: "0", count: 4 - $0.count) + $0 }.joined(separator: "-")
        let date = profile.fiscal.referenceDate(refund.originalDate)
        return ["\"\(padded)-\(date)-\(serialNumber)\"104M"] + (try items(refund.lines, profile)) + ["1T"]
    }

    private static func items(
        _ lines: [FiscalReceipt.Line], _ profile: XonXoffProfile
    ) throws(HardwareIssue) -> [String] {
        switch profile.discounts {
        case .onDepartment:
            return lines.map {
                $0.total < .zero ? "\(-$0.total.cents)H\($0.department)r3M" : item($0, profile)
            }
        case .unsupported:
            guard lines.allSatisfy({ $0.total >= .zero }) else {
                throw .rejected(code: "xonxoff-no-discount",
                                message: "gli sconti non sono supportati su questa RT")
            }
            return lines.map { item($0, profile) }
        case .onLastItem:
            return try itemsWithTheirDiscount(lines, profile)
        }
    }

    /// Ogni articolo seguito dalla sua parte dello sconto del reparto. Il totale
    /// per reparto, e quindi per aliquota, resta quello del conto.
    private static func itemsWithTheirDiscount(
        _ lines: [FiscalReceipt.Line], _ profile: XonXoffProfile
    ) throws(HardwareIssue) -> [String] {
        var discounts: [Int: Int] = [:]
        for line in lines where line.total < .zero {
            discounts[line.department, default: 0] -= line.total.cents
        }
        var commands: [String] = []
        for line in lines where line.total >= .zero {
            commands.append(item(line, profile))
            let share = min(discounts[line.department, default: 0], line.total.cents)
            guard share > 0 else { continue }
            commands.append("\(share)H3M")
            discounts[line.department, default: 0] -= share
        }
        guard discounts.values.allSatisfy({ $0 == 0 }) else {
            throw .rejected(code: "xonxoff-discount",
                            message: "lo sconto supera gli articoli del suo reparto")
        }
        return commands
    }

    private static func item(_ line: FiscalReceipt.Line, _ profile: XonXoffProfile) -> String {
        let quantity = line.quantity == 1 ? "" : "\(line.quantity)*"
        return "\"\(description(line.description, profile))\"\(quantity)\(line.unitPrice.cents)H\(line.department)R"
    }

    private static func customer(
        _ customer: FiscalCustomerData, _ profile: XonXoffProfile
    ) throws(HardwareIssue) -> String {
        let code: String
        var command = "@39F"
        switch customer {
        case .lottery(let value):
            guard let lottery = profile.lotteryCommand else {
                throw .rejected(code: "xonxoff-no-lottery",
                                message: "il codice lotteria non è supportato su questa RT")
            }
            code = value
            command = lottery
        case .taxCode(let value), .vatNumber(let value):
            code = value
        }
        guard code.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }) else {
            throw .rejected(code: "xonxoff-customer", message: "il codice del cliente non è valido")
        }
        return "\"\(code)\"\(command)"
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

/// La risposta alla domanda sullo stato: contatori, errore e carta.
struct XonXoffStatus: Equatable {
    let text: String
    let serialNumber: String
    let isDocumentOpen: Bool
    /// `000` se va tutto bene.
    let error: String
    let isPaperOut: Bool
    let documentNumber: String
    let closeNumber: String

    /// Lo stato fra i byte arrivati: apparecchio, matricola, scontrino, non
    /// fiscale, tastiera, errore, carta, ora, data, documento, chiusura.
    init?(in bytes: [UInt8]) {
        let received = String(decoding: bytes, as: UTF8.self)
        guard let match = received.firstMatch(
            of: /\dH(\w{8,12})H([01])H([01])H[01]H(\d{2,3})H([01])H\d{4}H\d{6}H(\d{4})H(\d{4})H2X/
        ) else { return nil }
        text = String(match.0)
        serialNumber = String(match.1)
        isDocumentOpen = match.2 == "1" || match.3 == "1"
        error = String(match.4)
        isPaperOut = match.5 == "1"
        documentNumber = String(match.6)
        closeNumber = String(match.7)
    }

    /// Perché non conviene cominciare un documento, se c'è un motivo.
    var obstacle: HardwareIssue? {
        if isPaperOut { return .paperOut }
        if error.contains(where: { $0 != "0" }) {
            return .rejected(code: "xonxoff-\(error)", message: "la RT segnala l'errore \(error): guarda il display")
        }
        if isDocumentOpen {
            return .rejected(code: "xonxoff-open", message: "sulla RT c'è già uno scontrino aperto: va chiuso o annullato")
        }
        return nil
    }
}
