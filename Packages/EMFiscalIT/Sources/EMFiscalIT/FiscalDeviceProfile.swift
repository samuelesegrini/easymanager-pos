public import Foundation

/// Il dialetto di una marca di registratore telematico, come dato.
///
/// Fino alla 0.1 i codici di pagamento e i testi dei richiami stavano cablati
/// nel driver Epson, con un commento che diceva «se la RT del locale li ha
/// altrove, si cambia QUI». Per una FP-81 andava bene; per una marca diversa
/// cambiano i codici, le etichette e perfino il formato della data nel
/// richiamo. Qui diventano un valore: una marca nuova è un profilo più un
/// trasporto sottile, non un pacchetto riscritto da capo.
///
/// Il profilo non sa *come* si parla al dispositivo (XML, comandi a stringa,
/// seriale): quello resta al driver. Sa solo *cosa* dire.
public struct FiscalDeviceProfile: Sendable, Equatable {
    /// Come la RT identifica un mezzo di pagamento.
    public struct PaymentCode: Sendable, Equatable, Hashable {
        /// Il tipo di pagamento, come lo numera la marca.
        public var type: Int
        /// Quale descrittore dentro quel tipo: è taratura del dispositivo.
        public var index: Int
        /// L'etichetta stampata sul documento.
        public var label: String

        /// Crea un codice di pagamento.
        /// - Parameters:
        ///   - type: Il tipo di pagamento, come lo numera la marca.
        ///   - index: Il descrittore dentro quel tipo; `0` se la marca non ne ha.
        ///   - label: L'etichetta stampata sul documento.
        public init(type: Int, index: Int = 0, label: String) {
            self.type = type
            self.index = index
            self.label = label
        }
    }

    /// L'operatore con cui il gestionale si presenta alla RT.
    public var operatorID: String
    /// I codici dei mezzi di pagamento che il dispositivo conosce.
    ///
    /// Un mezzo che manca non è battibile su questa marca: il driver deve
    /// rifiutare il documento invece di ripiegare su un codice a caso.
    public var paymentCodes: [PaymentMethod: PaymentCode]
    /// Il testo che richiama il documento originale nel saldo di un non
    /// riscosso. `{numero}` e `{data}` vengono sostituiti.
    public var settlementReference: String
    /// Il testo che richiama il documento originale in un reso. `{numero}` e
    /// `{data}` vengono sostituiti.
    public var refundReference: String
    /// Il formato della data nei richiami, nella sintassi di `DateFormatter`.
    public var referenceDateFormat: String

    /// Crea un profilo.
    /// - Parameters:
    ///   - operatorID: L'operatore configurato sulla RT.
    ///   - paymentCodes: I codici dei mezzi di pagamento supportati.
    ///   - settlementReference: Il modello del richiamo nel saldo di un non riscosso.
    ///   - refundReference: Il modello del richiamo in un reso.
    ///   - referenceDateFormat: Il formato della data nei richiami.
    public init(
        operatorID: String,
        paymentCodes: [PaymentMethod: PaymentCode],
        settlementReference: String = "SALDO DOC {numero} DEL {data}",
        refundReference: String = "RESO DOC {numero} DEL {data}",
        referenceDateFormat: String = "dd/MM/yyyy"
    ) {
        self.operatorID = operatorID
        self.paymentCodes = paymentCodes
        self.settlementReference = settlementReference
        self.refundReference = refundReference
        self.referenceDateFormat = referenceDateFormat
    }

    /// Il codice di un mezzo di pagamento, se la marca lo conosce.
    /// - Parameter method: Il mezzo di pagamento.
    /// - Returns: Il codice, oppure `nil` se il profilo non lo prevede.
    public func paymentCode(for method: PaymentMethod) -> PaymentCode? {
        paymentCodes[method]
    }

    /// Il richiamo al documento originale nel saldo di un non riscosso.
    /// - Parameters:
    ///   - documentNumber: Il numero del documento richiamato.
    ///   - date: La data del documento richiamato.
    /// - Returns: Il testo da stampare.
    public func settlementMessage(documentNumber: String, date: Date) -> String {
        fill(settlementReference, documentNumber: documentNumber, date: date)
    }

    /// Il richiamo al documento originale in un reso.
    /// - Parameters:
    ///   - documentNumber: Il numero del documento reso.
    ///   - date: La data del documento reso.
    /// - Returns: Il testo da stampare.
    public func refundMessage(documentNumber: String, date: Date) -> String {
        fill(refundReference, documentNumber: documentNumber, date: date)
    }

    /// La data nel formato del profilo.
    ///
    /// Formattatore fisso (`en_US_POSIX`, gregoriano, fuso di Roma): con la
    /// lingua di sistema un iPad inglese scriverebbe `8/1/2026` e la RT
    /// rifiuterebbe il riferimento. La giornata fiscale è quella italiana,
    /// qualunque sia il fuso del dispositivo.
    /// - Parameter date: La data da scrivere.
    /// - Returns: La data come la vuole la RT.
    public func referenceDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        formatter.dateFormat = referenceDateFormat
        return formatter.string(from: date)
    }

    /// Lo stesso profilo con un altro operatore.
    /// - Parameter operatorID: L'operatore configurato sulla RT.
    /// - Returns: Una copia del profilo che si presenta con quell'operatore.
    public func withOperator(_ operatorID: String) -> FiscalDeviceProfile {
        var copia = self
        copia.operatorID = operatorID
        return copia
    }

    private func fill(_ template: String, documentNumber: String, date: Date) -> String {
        template
            .replacingOccurrences(of: "{numero}", with: documentNumber)
            .replacingOccurrences(of: "{data}", with: referenceDate(date))
    }
}
