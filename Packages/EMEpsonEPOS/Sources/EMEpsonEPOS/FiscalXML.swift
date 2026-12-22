import Foundation
import EMHardwareKit
public import EMFiscalIT
import EMMoney

/// Il traduttore verso il dialetto Fiscal ePOS-Print delle RT Epson (serie FP).
///
/// Struttura di uno scontrino: apertura, una riga per prodotto, i pagamenti,
/// chiusura. Usato da ``EpsonFiscalDevice``.
public enum FiscalXML {
    /// Serializza uno scontrino fiscale nell'XML Fiscal ePOS-Print, con il
    /// profilo di una FP.
    /// - Parameters:
    ///   - receipt: Le righe e i pagamenti del documento.
    ///   - operatorID: L'identificativo operatore configurato sulla RT; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func receipt(_ receipt: FiscalReceipt, operatorID: String = "1") -> String {
        // Il profilo FP conosce tutti i mezzi di pagamento (lo verifica un
        // test): qui il rifiuto non può arrivare.
        try! self.receipt(receipt, profile: .epsonFP.withOperator(operatorID))
    }

    /// Serializza uno scontrino fiscale nell'XML Fiscal ePOS-Print.
    /// - Parameters:
    ///   - receipt: Le righe e i pagamenti del documento.
    ///   - profile: Codici di pagamento, operatore e testi dei richiami.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    /// - Throws: `HardwareIssue/rejected(code:message:)` se un pagamento usa un
    ///   mezzo che il profilo non prevede.
    public static func receipt(_ receipt: FiscalReceipt, profile: FiscalDeviceProfile) throws -> String {
        let operatorID = profile.operatorID
        var rows = "<beginFiscalReceipt operator=\"\(operatorID)\" />"
        // Il saldo di un corrispettivo non riscosso richiama il documento che
        // ha registrato l'operazione: senza il richiamo sarebbe una seconda
        // vendita, e il venduto risulterebbe doppio.
        if let riferimento = receipt.reference {
            let testo = escape(profile.settlementMessage(documentNumber: riferimento.documentNumber,
                                                         date: riferimento.date))
            rows += "<printRecMessage operator=\"\(operatorID)\" messageType=\"4\""
                + " message=\"\(testo)\" />"
        }
        for line in receipt.lines {
            // `unitPrice` va da 0,00 in su: uno sconto battuto come vendita
            // negativa e' un documento che la RT rifiuta. Il tipo 3 e' lo sconto
            // su un reparto, cioe' su un'aliquota: lo stesso riparto con cui la
            // cassa lo calcola.
            if line.total < .zero {
                rows += "<printRecItemAdjustment operator=\"\(operatorID)\" adjustmentType=\"3\""
                    + " description=\"\(escape(line.description))\""
                    + " amount=\"\(Money(cents: -line.total.cents).epsonXMLValue)\""
                    + " department=\"\(line.department)\" justification=\"1\" />"
                continue
            }
            rows += "<printRecItem operator=\"\(operatorID)\""
                + " description=\"\(escape(line.description))\""
                + " quantity=\"\(line.quantity)\""
                + " unitPrice=\"\(line.unitPrice.epsonXMLValue)\""
                + " department=\"\(line.department)\" justification=\"1\" />"
        }
        switch receipt.customer {
        case .lottery(let codice):
            // Fra le righe e il totale: dopo il primo pagamento la RT lo rifiuta.
            rows += "<printRecLotteryID operator=\"\(operatorID)\" code=\"\(escape(codice))\" />"
        case .taxCode, .vatNumber:
            throw HardwareIssue.rejected(code: "customer-data-unsupported",
                                         message: "codice fiscale e partita IVA non ancora supportati su questa RT")
        case nil:
            break
        }
        for payment in receipt.payments {
            let codice = try code(payment.method, in: profile)
            rows += "<printRecTotal operator=\"\(operatorID)\""
                + " description=\"\(escape(codice.label))\""
                + " payment=\"\(payment.amount.epsonXMLValue)\""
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

    /// Il codice di un mezzo di pagamento, o il rifiuto se il profilo non lo
    /// prevede: ripiegare su un altro codice dichiarerebbe all'AdE un incasso
    /// diverso da quello avvenuto.
    static func code(_ method: PaymentMethod,
                     in profile: FiscalDeviceProfile) throws -> FiscalDeviceProfile.PaymentCode {
        guard let codice = profile.paymentCode(for: method) else {
            throw HardwareIssue.rejected(code: "payment-not-configured",
                                         message: "pagamento \(method.rawValue) non previsto dal profilo della RT")
        }
        return codice
    }

    /// Serializza un documento di reso nell'XML Fiscal ePOS-Print.
    ///
    /// - Important: il riferimento al documento originale viaggia in un
    ///   `printRecMessage` di tipo 4, che è la forma documentata per il
    ///   «documento commerciale emesso per reso merce». Come per
    ///   ``transmissionQuery(operatorID:)``, **va confermato sulla RT del
    ///   locale** con una battitura di prova. Se la RT lo rifiuta il documento
    ///   non esce e nessuno registra niente: il rifiuto risale come
    ///   `HardwareIssue`, che è il comportamento giusto.
    /// - Parameters:
    ///   - refund: Le righe rese e il riferimento all'originale.
    ///   - operatorID: L'identificativo operatore; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func refund(_ refund: FiscalRefund, operatorID: String = "1") -> String {
        // Il reso si rimborsa in contanti, che il profilo FP prevede sempre.
        try! self.refund(refund, profile: .epsonFP.withOperator(operatorID))
    }

    /// Serializza un documento di reso nell'XML Fiscal ePOS-Print.
    /// - Parameters:
    ///   - refund: Le righe rese e il riferimento all'originale.
    ///   - profile: Codici di pagamento, operatore e testi dei richiami.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    /// - Throws: `HardwareIssue/rejected(code:message:)` se il profilo non
    ///   prevede il contante, con cui si rimborsa.
    public static func refund(_ refund: FiscalRefund, profile: FiscalDeviceProfile) throws -> String {
        let operatorID = profile.operatorID
        let riferimento = escape(profile.refundMessage(documentNumber: refund.originalDocumentNumber,
                                                       date: refund.originalDate))
        let contanti = try code(.contanti, in: profile)

        var rows = "<beginFiscalReceipt operator=\"\(operatorID)\" />"
        rows += "<printRecMessage operator=\"\(operatorID)\" messageType=\"4\""
            + " message=\"\(riferimento)\" />"
        for line in refund.lines {
            rows += "<printRecRefund operator=\"\(operatorID)\""
                + " description=\"\(escape(line.description))\""
                + " quantity=\"\(line.quantity)\""
                + " unitPrice=\"\(line.unitPrice.epsonXMLValue)\""
                + " department=\"\(line.department)\" justification=\"1\" />"
        }
        rows += "<printRecTotal operator=\"\(operatorID)\""
            + " description=\"\(escape(contanti.label))\""
            + " payment=\"\(refund.total.epsonXMLValue)\""
            + " paymentType=\"\(contanti.type)\""
            + " index=\"\(contanti.index)\""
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
    ///   `EpsonFiscalDevice.transmission(from:)` — sono i due soli punti, ed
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

    /// Genera l'XML per il rapporto X, la lettura intermedia che non chiude
    /// la giornata.
    /// - Parameter operatorID: L'identificativo operatore; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func xReport(operatorID: String = "1") -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerFiscalReport>
        <printXReport operator="\(operatorID)" />
        </printerFiscalReport>
        </Service>
        """
    }

    /// L'impulso che apre il cassetto collegato alla RT.
    /// - Parameter operatorID: L'identificativo operatore; `"1"` di default.
    /// - Returns: Il corpo XML pronto per il POST al registratore.
    public static func openDrawer(operatorID: String = "1") -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerCommand>
        <openDrawer operator="\(operatorID)" />
        </printerCommand>
        </Service>
        """
    }

    /// Le descrizioni finiscono dentro attributi XML: virgolette e & vanno neutralizzate.
    static func escape(_ s: String) -> String { EPOSPrintXML.escape(s) }
}
