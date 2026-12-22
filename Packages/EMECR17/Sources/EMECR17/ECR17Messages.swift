import EMHardwareKit
import EMMoney
import Foundation

/// I messaggi che la cassa manda, a campi di larghezza fissa.
///
/// I campi numerici si riempiono di zeri a sinistra. Le posizioni che i
/// commenti citano partono da uno, come nella documentazione dei gestori.
enum ECR17Request {
    /// L'importo massimo: otto cifre di centesimi.
    static let maxAmountCents = 99_999_999

    /// Richiesta di pagamento: 167 caratteri.
    static func payment(_ amount: Money, configuration: ECR17Configuration) throws(HardwareIssue) -> [UInt8] {
        guard amount.cents > 0, amount.cents <= maxAmountCents else {
            throw .rejected(code: "amount-out-of-range",
                            message: "l'importo non è fra quelli che il POS accetta")
        }
        let register = try numeric(configuration.cashRegisterID, field: "cassa")
        return Array((
            try header("P", configuration)
                + register
                + "0"        // nessun dato aggiuntivo in coda
                + "00"
                + "0"        // la carta non è già inserita
                + "0"        // il tipo di carta lo sceglie il terminale
                + zeroPadded(String(amount.cents), to: 8)
                + String(repeating: " ", count: 128)
                + "00000000"
        ).utf8)
    }

    /// Richiesta dell'ultimo esito: il terminale ripete la risposta che ha dato.
    static func lastResult(_ configuration: ECR17Configuration) throws(HardwareIssue) -> [UInt8] {
        let register = try numeric(configuration.cashRegisterID, field: "cassa")
        return Array((try header("G", configuration) + register + "0" + "000").utf8)
    }

    /// Richiesta di stato: non muove niente.
    static func status(_ configuration: ECR17Configuration) throws(HardwareIssue) -> [UInt8] {
        Array(try header("s", configuration).utf8)
    }

    private static func header(
        _ code: Character, _ configuration: ECR17Configuration
    ) throws(HardwareIssue) -> String {
        try numeric(configuration.terminalID, field: "terminale") + "0" + String(code)
    }

    private static func numeric(_ text: String, field: String) throws(HardwareIssue) -> String {
        guard !text.isEmpty, text.utf8.count <= 8, text.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw .rejected(code: "ecr17-configuration",
                            message: "il codice \(field) del POS va da una a otto cifre")
        }
        return zeroPadded(text, to: 8)
    }

    private static func zeroPadded(_ text: String, to width: Int) -> String {
        String(repeating: "0", count: max(0, width - text.utf8.count)) + text
    }
}

/// Un messaggio applicativo ricevuto, letto per posizione.
struct ECR17Message: Equatable {
    let bytes: [UInt8]

    /// Il codice dell'operazione, in posizione 10.
    var code: Character? { field(at: 10, length: 1).first }

    /// Un campo a partire dalla posizione `position`, senza spazi ai lati. Un
    /// messaggio più corto del previsto dà un campo vuoto, non un crash: i
    /// gestori tagliano la coda quando non hanno niente da metterci.
    func field(at position: Int, length: Int) -> String {
        let start = position - 1
        guard start < bytes.count else { return "" }
        let slice = bytes[start..<min(start + length, bytes.count)]
        return String(decoding: slice, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Una riga di scontrino mandata alla cassa: si conferma e si ignora, perché
    /// il terminale stampa per conto suo.
    var isReceiptLine: Bool { code == "S" }

    /// L'esito di un pagamento, anche con cambio valuta.
    var isPaymentResult: Bool { code == "E" || code == "V" }

    /// L'esito, nel vocabolario del kit.
    var paymentOutcome: PaymentOutcome {
        switch field(at: 11, length: 2) {
        case "00":
            return .approved(reference: reference)
        case "01":
            let description = field(at: 13, length: 24)
            return .declined(reason: description.isEmpty ? "operazione rifiutata" : description)
        case "05":
            return .declined(reason: "carta non presente")
        case "09":
            return .declined(reason: "richiesta non riconosciuta dal terminale")
        case let code:
            // Un codice che non si conosce non dice che la carta sia salva.
            return .uncertain(reason: "esito \(code.isEmpty ? "mancante" : code)")
        }
    }

    /// STAN e codice di autorizzazione: i due numeri che si ritrovano sullo
    /// scontrino del POS.
    var reference: String {
        let stan = field(at: 60, length: 6)
        let authorization = field(at: 35, length: 6)
        return [
            stan.isEmpty ? nil : "STAN \(stan)",
            authorization.isEmpty ? nil : "AUT \(authorization)",
        ].compactMap(\.self).joined(separator: " · ")
    }

    /// Quando il gestore ha registrato l'operazione.
    ///
    /// Il campo è `GGGOOMM`: il giorno dell'anno, senza l'anno. Si prende l'anno
    /// che porta la data più vicina a `now`, perché a Capodanno l'ultima
    /// operazione è del 365.
    func completedAt(now: Date, calendar: Calendar) -> Date? {
        let raw = field(at: 41, length: 7)
        guard raw.utf8.count == 7, raw.utf8.allSatisfy({ (48...57).contains($0) }),
              let day = Int(raw.prefix(3)), (1...366).contains(day),
              let hour = Int(raw.dropFirst(3).prefix(2)), hour < 24,
              let minute = Int(raw.suffix(2)), minute < 60 else { return nil }
        let year = calendar.component(.year, from: now)
        return [year - 1, year, year + 1]
            .compactMap { year -> Date? in
                guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                      let date = calendar.date(byAdding: .day, value: day - 1, to: start) else { return nil }
                return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date)
            }
            .min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }
}
