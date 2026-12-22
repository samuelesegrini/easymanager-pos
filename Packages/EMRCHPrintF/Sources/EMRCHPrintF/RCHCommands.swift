import Foundation
public import EMFiscalIT
import EMHardwareKit
import EMMoney

/// Il traduttore verso il protocollo RCH (Print!F, Onda RT) del web server
/// della RT: una lista di comandi a stringa dentro `<Service><cmd>…</cmd></Service>`.
///
/// Sintassi di una riga di vendita: `=R<reparto>/$<centesimi>[/*<quantità>]/(<descrizione>)`.
/// I pagamenti sono `=T<tipo>/$<centesimi>` dopo il subtotale `=S`; la
/// chiusura giornaliera passa in modo Z (`=C3`), esegue la funzione 10 e
/// torna in registrazione (`=C1`).
///
/// - Important: le fonti sono pubbliche ma **non ufficiali**: gli esempi del
///   forum iprogrammatori.it («PrintF esempio scontrino») e il driver MIT
///   `rt-fiscale`, che dichiara a sua volta di non essere stato provato su una
///   RT RCH vera. Nemmeno questo lo è. Prima del go-live si confrontano i
///   comandi con il manuale RCH del dispositivo, da Hardware ▸ Diagnostica RT.
public enum RCHCommands {
    /// La lunghezza massima di una descrizione: le RT RCH stampano righe da 32.
    static let maxDescription = 32

    /// I comandi di uno scontrino: azzeramento, righe, subtotale, pagamenti.
    /// - Parameters:
    ///   - receipt: Le righe e i pagamenti del documento.
    ///   - profile: I codici di pagamento della RT.
    /// - Returns: I comandi, in ordine di invio.
    /// - Throws: `HardwareIssue/rejected(code:message:)` se lo scontrino
    ///   richiama un altro documento (il saldo di un non riscosso, che il
    ///   protocollo pubblico non documenta), porta un dato del cliente o usa un pagamento che il profilo
    ///   non prevede.
    public static func receipt(_ receipt: FiscalReceipt, profile: FiscalDeviceProfile) throws -> [String] {
        if receipt.reference != nil {
            throw HardwareIssue.rejected(code: "rch-no-settlement",
                                         message: "il saldo di un non riscosso non è supportato sulla RT RCH")
        }
        if receipt.customer != nil {
            throw HardwareIssue.rejected(code: "rch-no-customer-data",
                                         message: "codice lotteria, codice fiscale e partita IVA non sono supportati sulla RT RCH")
        }
        var comandi = ["=K"]
        for line in receipt.lines {
            comandi.append(item(line))
        }
        comandi.append("=S")
        for payment in receipt.payments {
            guard let codice = profile.paymentCode(for: payment.method) else {
                throw HardwareIssue.rejected(code: "payment-not-configured",
                                             message: "pagamento \(payment.method.rawValue) non previsto dal profilo della RT")
            }
            comandi.append("=T\(codice.type)/$\(payment.amount.cents)")
        }
        return comandi
    }

    /// I comandi della chiusura giornaliera: modo Z, chiusura con invio dei
    /// corrispettivi, ritorno in registrazione.
    public static func dailyClose() -> [String] {
        ["=C3", "=C10", "=C1"]
    }

    /// Il corpo XML da mandare a `service.cgi`.
    /// - Parameter commands: I comandi, in ordine.
    /// - Returns: L'XML con un `<cmd>` per comando.
    public static func xml(_ commands: [String]) -> String {
        let righe = commands.map { "<cmd>\(escape($0))</cmd>" }.joined()
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Service>\(righe)</Service>"
    }

    static func item(_ line: FiscalReceipt.Line) -> String {
        let quantita = line.quantity == 1 ? "" : "/*\(line.quantity)"
        return "=R\(line.department)/$\(line.unitPrice.cents)\(quantita)/(\(description(line.description)))"
    }

    /// Parentesi e barra chiudono i campi del comando, e i caratteri di
    /// controllo spezzerebbero la riga: fuori tutti, poi un taglio a 32.
    static func description(_ text: String) -> String {
        let vietati = CharacterSet(charactersIn: "()/<>&").union(.controlCharacters)
        let pulito = text.unicodeScalars
            .map { vietati.contains($0) ? " " : String($0) }
            .joined()
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        return String((pulito.isEmpty ? "-" : pulito).prefix(maxDescription))
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
