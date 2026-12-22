public import Foundation

/// Come un terminale calcola il carattere di controllo dei messaggi.
///
/// Il protocollo è uno, le interpretazioni no: ogni gestore ha scelto quali
/// delimitatori entrano nel conto. Se il terminale non risponde o rifiuta tutto,
/// è la prima cosa da provare.
public enum ECR17LRCMode: String, Sendable, Equatable, CaseIterable, Codable {
    /// Solo il contenuto, senza delimitatori. È la più diffusa.
    case standard = "std"
    /// Contenuto e i due delimitatori, `STX` ed `ETX`.
    case withSTX = "stx"
    /// Contenuto ed `ETX`.
    case withETX = "noext"
    /// `STX` e contenuto.
    case withSTXOnly = "stx_noext"

    var includesSTX: Bool { self == .withSTX || self == .withSTXOnly }
    var includesETX: Bool { self == .withSTX || self == .withETX }
}

/// I dati con cui la cassa si presenta a un terminale.
///
/// Li dà chi installa il POS: la porta e il codice terminale si leggono anche
/// nel menu del dispositivo, alla voce del collegamento con la cassa.
public struct ECR17Configuration: Sendable, Equatable {
    /// La porta quando l'indirizzo non la dice.
    public static let defaultPort = 1024

    /// L'indirizzo, come `"ip"` oppure `"ip:porta"`.
    public var host: String
    /// Il codice del terminale (TID), fino a otto cifre.
    public var terminalID: String
    /// L'identificativo della cassa, fino a otto cifre.
    public var cashRegisterID: String
    /// Come si calcola il carattere di controllo.
    public var lrcMode: ECR17LRCMode
    /// Quanto aspettare la connessione, in secondi.
    public var connectionTimeout: TimeInterval
    /// Quanto silenzio sopportare durante un pagamento, in secondi.
    ///
    /// Riparte a ogni messaggio del terminale: deve coprire un cliente che cerca
    /// la carta, non l'intera operazione.
    public var paymentTimeout: TimeInterval
    /// Quanto aspettare le risposte che non dipendono da un cliente, in secondi.
    public var inquiryTimeout: TimeInterval

    /// Crea la configurazione di un terminale.
    public init(
        host: String,
        terminalID: String,
        cashRegisterID: String = "1",
        lrcMode: ECR17LRCMode = .standard,
        connectionTimeout: TimeInterval = 5,
        paymentTimeout: TimeInterval = 120,
        inquiryTimeout: TimeInterval = 10
    ) {
        self.host = host
        self.terminalID = terminalID
        self.cashRegisterID = cashRegisterID
        self.lrcMode = lrcMode
        self.connectionTimeout = connectionTimeout
        self.paymentTimeout = paymentTimeout
        self.inquiryTimeout = inquiryTimeout
    }
}
