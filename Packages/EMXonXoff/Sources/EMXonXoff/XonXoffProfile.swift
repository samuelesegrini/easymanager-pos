public import EMFiscalIT

/// Il dialetto XON/XOFF di una marca.
///
/// Il protocollo è quello dei tasti della cassa, e ogni marca ha i suoi: qui sta
/// quello che cambia, come dato. Una funzione che la specifica della marca non
/// descrive resta spenta, e il driver la rifiuta invece di provarci.
public struct XonXoffProfile: Sendable, Equatable {
    /// I codici di pagamento, le etichette e l'operatore. Il codice è quello che
    /// precede la `T`.
    public var fiscal: FiscalDeviceProfile
    /// La lunghezza massima di una descrizione.
    public var maxDescription: Int
    /// Dove la RT accetta uno sconto a valore.
    public var discounts: Discounts
    /// Il comando che segue il codice lotteria fra virgolette; `nil` se la
    /// specifica non lo prevede. Il codice fiscale e la partita IVA li accettano
    /// tutte.
    public var lotteryCommand: String?
    /// Come si viene a sapere che un documento è uscito.
    public var confirmation: Confirmation

    /// Dove si può battere uno sconto a valore.
    public enum Discounts: Sendable, Equatable {
        /// La specifica non lo descrive: il driver lo rifiuta.
        case unsupported
        /// Su un reparto, da solo.
        case onDepartment
        /// Solo sull'ultimo articolo battuto: il driver lo divide fra gli
        /// articoli dello stesso reparto.
        case onLastItem
    }

    /// Come la RT dice che un documento è uscito.
    public enum Confirmation: Sendable, Equatable {
        /// Manda da sola una riga a documento chiuso, se è stata accesa.
        /// `dailyClose` dice se la manda anche per la chiusura, `acknowledged` se
        /// la ripete finché la cassa non risponde.
        case endLine(dailyClose: Bool, acknowledged: Bool)
        /// Risponde alla domanda sullo stato con i suoi contatori: il documento è
        /// uscito se il numero è avanzato.
        case status
    }

    /// Crea un dialetto.
    public init(
        fiscal: FiscalDeviceProfile, maxDescription: Int, discounts: Discounts,
        lotteryCommand: String?, confirmation: Confirmation
    ) {
        self.fiscal = fiscal
        self.maxDescription = maxDescription
        self.discounts = discounts
        self.lotteryCommand = lotteryCommand
        self.confirmation = confirmation
    }

    /// Epson serie FP, dalla specifica XON/XOFF revisione 6.1.
    ///
    /// Sulla RT: `SET 14/35` a 1 accende il protocollo, `SET 14/42` la conferma
    /// di fine documento.
    public static let epson = XonXoffProfile(
        fiscal: FiscalDeviceProfile(operatorID: "1", paymentCodes: [
            .contanti: .init(type: 1, label: "Contante"),
            .elettronico: .init(type: 201, label: "Elettronico"),
            .buonoPasto: .init(type: 301, label: "Buono pasto"),
            .nonRiscosso: .init(type: 50, label: "Non riscosso"),
        ]),
        maxDescription: 38, discounts: .onDepartment, lotteryCommand: "@39F",
        confirmation: .endLine(dailyClose: true, acknowledged: false)
    )

    /// EDIT, dalla specifica dell'aprile 2012, che è anteriore alle RT.
    ///
    /// Il codice della carta cambia da un modello all'altro e la specifica non lo
    /// dice: finché non lo si imposta con ``withCardPayment(code:)`` i pagamenti
    /// elettronici si rifiutano. Sulla RT, menu `820`, va accesa la riga di
    /// chiusura al PC.
    public static let edit = XonXoffProfile(
        fiscal: FiscalDeviceProfile(operatorID: "1", paymentCodes: [
            .contanti: .init(type: 1, label: "Contante"),
        ]),
        maxDescription: 22, discounts: .unsupported, lotteryCommand: nil,
        confirmation: .endLine(dailyClose: false, acknowledged: true)
    )

    /// DTR (Dcash, Dpalm, Dprint, Dflex), dalla specifica XON/XOFF revisione 2.1.
    ///
    /// Sulla RT, in assetto `SET`, `SET FP PORT` va messo su Ethernet. Il non
    /// riscosso manca perché la specifica ne ha tre e non dice quale spetta alla
    /// ristorazione: si rifiuta.
    public static let dtr = XonXoffProfile(
        fiscal: FiscalDeviceProfile(operatorID: "1", paymentCodes: [
            .contanti: .init(type: 1, label: "Contanti"),
            .elettronico: .init(type: 3, label: "Carta di credito"),
            .buonoPasto: .init(type: 5, label: "Ticket"),
        ], referenceDateFormat: "ddMMyyyy"),
        maxDescription: 22, discounts: .onLastItem, lotteryCommand: "L", confirmation: .status
    )

    /// Lo stesso dialetto con il codice con cui questa RT registra la carta.
    public func withCardPayment(code: Int) -> XonXoffProfile {
        var copy = self
        copy.fiscal.paymentCodes[.elettronico] = .init(type: code, label: "Elettronico")
        return copy
    }
}
