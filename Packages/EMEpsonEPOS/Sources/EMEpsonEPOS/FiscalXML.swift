import Foundation
import EMHardwareKit

/// Il traduttore verso il dialetto Fiscal ePOS-Print delle RT Epson (serie FP).
///
/// Struttura di uno scontrino: apertura, una riga per prodotto, i pagamenti,
/// chiusura. Usato da ``EpsonFiscalRegister``.
public enum FiscalXML {
    /// Codici pagamento della RT: tipo e indice del descrittore.
    ///
    /// 0 contanti, 2 elettronico, 3 non riscosso. Il buono pasto sta sul tipo 3
    /// con indice 1: sulle RT italiane i ticket si configurano come corrispettivo
    /// non riscosso con un proprio descrittore, e l'indice sceglie quale.
    ///
    // ponytail: tipo e indice sono la manopola di taratura, come la mappa dei
    // reparti IVA in EMCheckout/FiscalMapping. Se la RT del locale ha i ticket
    // altrove si cambia QUI, e basta. Un valore sbagliato non perde denaro:
    // sbaglia la ripartizione sul rapporto Z, e si vede con una battitura di
    // prova prima del go-live (vedi la checklist finale del piano).
    static func paymentCode(_ method: PaymentMethod) -> (type: Int, index: Int) {
        switch method {
        case .contanti: (0, 0)
        case .elettronico: (2, 0)
        case .nonRiscosso: (3, 0)
        case .buonoPasto: (3, 1)
        }
    }

    static func label(_ method: PaymentMethod) -> String {
        switch method {
        case .contanti: "Contante"
        case .elettronico: "Elettronico"
        case .nonRiscosso: "Non riscosso"
        case .buonoPasto: "Buono pasto"
        }
    }

    /// Serializza uno scontrino fiscale nell'XML Fiscal ePOS-Print.
    /// - Parameters:
    ///   - receipt: Le righe e i pagamenti del documento.
    ///   - operatorID: L'identificativo operatore configurato sulla RT; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func receipt(_ receipt: FiscalReceipt, operatorID: String = "1") -> String {
        var rows = "<beginFiscalReceipt operator=\"\(operatorID)\" />"
        // Il saldo di un corrispettivo non riscosso richiama il documento che
        // ha registrato l'operazione: senza il richiamo sarebbe una seconda
        // vendita, e il venduto risulterebbe doppio.
        if let riferimento = receipt.reference {
            let giorno = dataDocumento.string(from: riferimento.date)
            let testo = escape("SALDO DOC \(riferimento.documentNumber) DEL \(giorno)")
            rows += "<printRecMessage operator=\"\(operatorID)\" messageType=\"4\""
                + " message=\"\(testo)\" />"
        }
        for line in receipt.lines {
            rows += "<printRecItem operator=\"\(operatorID)\""
                + " description=\"\(escape(line.description))\""
                + " quantity=\"\(line.quantity)\""
                + " unitPrice=\"\(line.unitPrice.xmlValue)\""
                + " department=\"\(line.department)\" justification=\"1\" />"
        }
        for payment in receipt.payments {
            let codice = paymentCode(payment.method)
            rows += "<printRecTotal operator=\"\(operatorID)\""
                + " description=\"\(escape(label(payment.method)))\""
                + " payment=\"\(payment.amount.xmlValue)\""
                + " paymentType=\"\(codice.type)\""
                + " index=\"\(codice.index)\" justification=\"1\" />"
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

    /// La data del documento originale nel formato che la RT si aspetta.
    ///
    /// Formattatore fisso (`en_US_POSIX`, gregoriano, fuso del locale): con la
    /// lingua di sistema un iPad inglese scriverebbe `8/1/2026` e la RT
    /// rifiuterebbe il riferimento. È la stessa ragione per cui
    /// `SalaFlowModel.hhmm` fissa il proprio.
    static let dataDocumento: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    /// Serializza un documento di reso nell'XML Fiscal ePOS-Print.
    ///
    /// - Important: il riferimento al documento originale viaggia in un
    ///   `printRecMessage` di tipo 4, che è la forma documentata per il
    ///   «documento commerciale emesso per reso merce». Come per
    ///   ``transmissionQuery(operatorID:)``, **va confermato sulla RT del
    ///   locale** con una battitura di prova. Se la RT lo rifiuta il documento
    ///   non esce e nessuno registra niente: il rifiuto risale come
    ///   `HardwareError`, che è il comportamento giusto.
    /// - Parameters:
    ///   - refund: Le righe rese e il riferimento all'originale.
    ///   - operatorID: L'identificativo operatore; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func refund(_ refund: FiscalRefund, operatorID: String = "1") -> String {
        let giorno = dataDocumento.string(from: refund.originalDate)
        let riferimento = escape("RESO DOC \(refund.originalDocumentNumber) DEL \(giorno)")

        var rows = "<beginFiscalReceipt operator=\"\(operatorID)\" />"
        rows += "<printRecMessage operator=\"\(operatorID)\" messageType=\"4\""
            + " message=\"\(riferimento)\" />"
        for line in refund.lines {
            rows += "<printRecRefund operator=\"\(operatorID)\""
                + " description=\"\(escape(line.description))\""
                + " quantity=\"\(line.quantity)\""
                + " unitPrice=\"\(line.unitPrice.xmlValue)\""
                + " department=\"\(line.department)\" justification=\"1\" />"
        }
        rows += "<printRecTotal operator=\"\(operatorID)\""
            + " description=\"\(escape(label(.contanti)))\""
            + " payment=\"\(refund.total.xmlValue)\""
            + " paymentType=\"\(paymentCode(.contanti).type)\""
            + " index=\"\(paymentCode(.contanti).index)\""
            + " justification=\"1\" />"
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

    /// La domanda da fare alla RT per sapere com'è andato l'ultimo invio dei
    /// corrispettivi all'Agenzia delle Entrate.
    ///
    /// - Important: comando e nomi degli elementi vengono dal manuale Fiscal
    ///   ePOS-Print, **non da una prova su una FP-81 II**. Se il dispositivo del
    ///   locale risponde altro, si corregge qui e in
    ///   ``EpsonFiscalRegister/transmission(from:)`` — sono i due soli punti, ed
    ///   entrambi sono coperti da test con risposte finte. Fino ad allora
    ///   l'esito resta `sconosciuto`, che è la risposta onesta.
    /// - Parameter operatorID: L'identificativo operatore; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func transmissionQuery(operatorID: String = "1") -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerCommand>
        <queryPrinterStatus operator="\(operatorID)" statusType="6" />
        </printerCommand>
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
