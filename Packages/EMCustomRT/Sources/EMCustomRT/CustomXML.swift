public import EMFiscalIT
import EMHardwareKit
import EMMoney
import Foundation

/// Il traduttore verso l'XML del Web Service delle RT Custom.
///
/// ## Le quantità
///
/// Le fonti non sono d'accordo su come si scrivono: una le moltiplica per mille,
/// un'altra racconta che la RT le ignora. Una riga battuta per un pezzo solo, o
/// per mille, è un corrispettivo sbagliato. Perciò la quantità sta nella
/// descrizione e la riga porta il suo totale, che non si può fraintendere.
public enum CustomXML {
    /// La lunghezza massima di una descrizione.
    static let maxDescription = 38

    /// Uno scontrino: righe, sconti, dato del cliente e pagamenti.
    /// - Throws: `HardwareIssue.rejected(code:message:)` se lo scontrino richiama
    ///   un altro documento o usa un pagamento che il profilo non prevede.
    public static func receipt(_ receipt: FiscalReceipt, profile: FiscalDeviceProfile) throws -> String {
        guard receipt.reference == nil else {
            throw HardwareIssue.rejected(code: "custom-no-settlement",
                                         message: "il saldo di un non riscosso non è supportato sulla RT Custom")
        }
        var rows = element("beginFiscalReceipt")
        if case .lottery(let code) = receipt.customer {
            rows += element("setLotteryCode", [("code", code)])
        }
        rows += receipt.lines.map(item).joined()
        switch receipt.customer {
        case .taxCode(let code), .vatNumber(let code):
            rows += element("printRecMessage", [("message", code), ("messageType", "3"), ("font", "B")])
        case .lottery, nil:
            break
        }
        for payment in receipt.payments {
            rows += try total(payment.method, payment.amount, profile)
        }
        return document("printerFiscalReceipt", rows + element("endFiscalReceiptCut"))
    }

    /// Un reso, che richiama il documento originale per chiusura, numero e data.
    /// - Throws: `HardwareIssue.rejected(code:message:)` se il numero
    ///   dell'originale non ha la forma `0042-0007`.
    public static func refund(
        _ refund: FiscalRefund, serialNumber: String, profile: FiscalDeviceProfile
    ) throws -> String {
        let number = refund.originalDocumentNumber.split(separator: "-", omittingEmptySubsequences: false)
        guard number.count == 2, number.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            throw HardwareIssue.rejected(code: "custom-document-number",
                                         message: "il numero dell'originale va scritto come sullo scontrino, per esempio 0042-0007")
        }
        var rows = element("beginRtDocRefund", [
            ("docRefZ", padded(number[0])),
            ("docRefNumber", padded(number[1])),
            ("docDate", profile.referenceDate(refund.originalDate)),
            ("checkOnly", "0"),
            ("fiscalSerial", serialNumber),
        ])
        rows += refund.lines.map(item).joined()
        rows += try total(.contanti, refund.total, profile)
        return document("printerFiscalReceipt", rows + element("endFiscalReceiptCut"))
    }

    /// Il rapporto X, che non chiude la giornata.
    static func xReport(operatorID: String) -> String {
        document("printerFiscalReport", element("printXReport", [("operator", operatorID)]))
    }

    /// La chiusura giornaliera. La RT aspetta la carta e la trasmissione: con
    /// meno di trenta secondi una fonte la dà per fallita.
    static func zReport(operatorID: String) -> String {
        document("printerFiscalReport", element("printZReport", [("operator", operatorID), ("timeout", "30000")]))
    }

    /// Un comando senza dati, come `queryPrinterStatus`.
    static func command(_ name: String, _ attributes: [(String, String)] = []) -> String {
        document("printerCommand", element(name, attributes))
    }

    private static func item(_ line: FiscalReceipt.Line) -> String {
        guard line.total >= .zero else {
            return element("printRecItemAdjustment", [
                ("description", description(line.description)),
                ("department", String(line.department)),
                ("amount", String(-line.total.cents)),
                ("adjustmentType", "3"),
            ])
        }
        let quantity = line.quantity == 1 ? "" : "\(line.quantity) x "
        return element("printRecItem", [
            ("description", description(quantity + line.description)),
            ("unitPrice", String(line.total.cents)),
            ("department", String(line.department)),
        ])
    }

    private static func total(
        _ method: PaymentMethod, _ amount: Money, _ profile: FiscalDeviceProfile
    ) throws -> String {
        guard let code = profile.paymentCode(for: method) else {
            throw HardwareIssue.rejected(code: "payment-not-configured",
                                         message: "pagamento \(method.rawValue) non previsto dal profilo della RT")
        }
        return element("printRecTotal", [
            ("description", code.label),
            ("payment", String(amount.cents)),
            ("paymentType", String(code.type)),
        ])
    }

    private static func padded(_ digits: Substring) -> String {
        String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }

    private static func description(_ text: String) -> String {
        let clean = text.split { $0.isWhitespace || $0.asciiValue.map { $0 < 0x20 } == true }.joined(separator: " ")
        return String((clean.isEmpty ? "-" : clean).prefix(maxDescription))
    }

    private static func document(_ name: String, _ content: String) -> String {
        "<?xml version=\"1.0\" encoding=\"utf-8\"?><\(name)>\(content)</\(name)>"
    }

    private static func element(_ name: String, _ attributes: [(String, String)] = []) -> String {
        "<\(name)" + attributes.map { " \($0.0)=\"\(escape($0.1))\"" }.joined() + " />"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
