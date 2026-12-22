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
    /// `true` se uno sconto a valore si può battere su un reparto.
    public var discountsOnDepartment: Bool
    /// `true` se la RT accetta il codice lotteria; il codice fiscale e la partita
    /// IVA li accettano tutte.
    public var acceptsLottery: Bool
    /// `true` se anche la chiusura giornaliera manda la conferma.
    public var confirmsDailyClose: Bool
    /// `true` se la RT ripete la conferma finché la cassa non risponde.
    public var wantsAcknowledgement: Bool

    /// Crea un dialetto.
    public init(
        fiscal: FiscalDeviceProfile, maxDescription: Int, discountsOnDepartment: Bool,
        acceptsLottery: Bool, confirmsDailyClose: Bool, wantsAcknowledgement: Bool
    ) {
        self.fiscal = fiscal
        self.maxDescription = maxDescription
        self.discountsOnDepartment = discountsOnDepartment
        self.acceptsLottery = acceptsLottery
        self.confirmsDailyClose = confirmsDailyClose
        self.wantsAcknowledgement = wantsAcknowledgement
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
        maxDescription: 38, discountsOnDepartment: true, acceptsLottery: true,
        confirmsDailyClose: true, wantsAcknowledgement: false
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
        maxDescription: 22, discountsOnDepartment: false, acceptsLottery: false,
        confirmsDailyClose: false, wantsAcknowledgement: true
    )

    /// Lo stesso dialetto con il codice con cui questa RT registra la carta.
    public func withCardPayment(code: Int) -> XonXoffProfile {
        var copy = self
        copy.fiscal.paymentCodes[.elettronico] = .init(type: code, label: "Elettronico")
        return copy
    }
}
