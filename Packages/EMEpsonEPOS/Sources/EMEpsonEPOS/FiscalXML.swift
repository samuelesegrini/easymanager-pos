import Foundation
import EMHardwareKit

/// Il traduttore verso il dialetto Fiscal ePOS-Print delle RT Epson (serie FP).
///
/// Struttura di uno scontrino: apertura, una riga per prodotto, i pagamenti,
/// chiusura. Usato da ``EpsonFiscalRegister``.
public enum FiscalXML {
    /// Codici pagamento della RT: 0 contanti, 2 elettronico, 3 non riscosso.
    static func paymentCode(_ method: PaymentMethod) -> Int {
        switch method {
        case .contanti: 0
        case .elettronico: 2
        case .nonRiscosso: 3
        }
    }

    static func label(_ method: PaymentMethod) -> String {
        switch method {
        case .contanti: "Contante"
        case .elettronico: "Elettronico"
        case .nonRiscosso: "Non riscosso"
        }
    }

    /// Serializza uno scontrino fiscale nell'XML Fiscal ePOS-Print.
    /// - Parameters:
    ///   - receipt: Le righe e i pagamenti del documento.
    ///   - operatorID: L'identificativo operatore configurato sulla RT; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func receipt(_ receipt: FiscalReceipt, operatorID: String = "1") -> String {
        var rows = "<beginFiscalReceipt operator=\"\(operatorID)\" />"
        for line in receipt.lines {
            rows += "<printRecItem operator=\"\(operatorID)\""
                + " description=\"\(escape(line.description))\""
                + " quantity=\"\(line.quantity)\""
                + " unitPrice=\"\(line.unitPrice.xmlValue)\""
                + " department=\"\(line.department)\" justification=\"1\" />"
        }
        for payment in receipt.payments {
            rows += "<printRecTotal operator=\"\(operatorID)\""
                + " description=\"\(escape(label(payment.method)))\""
                + " payment=\"\(payment.amount.xmlValue)\""
                + " paymentType=\"\(paymentCode(payment.method))\""
                + " index=\"0\" justification=\"1\" />"
        }
        rows += "<endFiscalReceipt operator=\"\(operatorID)\" />"

        return """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerFiscalReceipt>
        \(rows)
        </printerFiscalReceipt>
        </Service>
        """
    }

    /// Genera l'XML per la chiusura giornaliera (rapporto Z).
    /// - Parameter operatorID: L'identificativo operatore; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func zReport(operatorID: String = "1") -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerFiscalReport>
        <printZReport operator="\(operatorID)" />
        </printerFiscalReport>
        </Service>
        """
    }

    /// Le descrizioni finiscono dentro attributi XML: virgolette e & vanno neutralizzate.
    static func escape(_ s: String) -> String { EPOSPrintXML.escape(s) }
}
