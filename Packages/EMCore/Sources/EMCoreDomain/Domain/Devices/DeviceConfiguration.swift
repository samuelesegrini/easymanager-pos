public import Foundation

/// A configured hardware endpoint understood by the application composition layer.
public struct DeviceConfiguration: Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let kind: String
    public let driver: String
    public let host: String
    public let department: String?
    public let active: Bool
    /// Stampa i preconti. Al più un dispositivo attivo.
    public let printsBill: Bool
    /// Ha il cassetto dei contanti collegato. Al più un dispositivo attivo.
    public let opensDrawer: Bool
    /// Il numero del terminale, per un POS Protocollo 17.
    public let terminalId: String?
    /// Il numero della cassa che il POS si aspetta.
    public let cashRegisterId: String?
    /// Come il POS calcola il controllo dei messaggi (`std`, `stx`, `noext`,
    /// `stx_noext`); `nil` per provare il più diffuso.
    public let lrcMode: String?
    /// Il modello scelto nell'elenco dell'app, per mostrarlo.
    public let model: String?
    /// `rete` o `bluetooth`. In Bluetooth ``host`` è il nome con cui la
    /// stampante si annuncia.
    public let connection: String
    /// Quanti caratteri stanno su una riga di carta.
    public let paperColumns: Int?
    /// I caratteri che la stampante conosce: `pc858` o `ascii`.
    public let characterSet: String?
    /// La matricola, per le RT che la chiedono come password.
    public let serialNumber: String?
    /// Il codice del pagamento elettronico programmato nella RT.
    public let cardPaymentCode: Int?

    public init(
        id: UUID,
        name: String,
        kind: String,
        driver: String,
        host: String,
        department: String?,
        active: Bool,
        printsBill: Bool = false,
        opensDrawer: Bool = false,
        terminalId: String? = nil,
        cashRegisterId: String? = nil,
        lrcMode: String? = nil,
        model: String? = nil,
        connection: String = "rete",
        paperColumns: Int? = nil,
        characterSet: String? = nil,
        serialNumber: String? = nil,
        cardPaymentCode: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.driver = driver
        self.host = host
        self.department = department
        self.active = active
        self.printsBill = printsBill
        self.opensDrawer = opensDrawer
        self.terminalId = terminalId
        self.cashRegisterId = cashRegisterId
        self.lrcMode = lrcMode
        self.model = model
        self.connection = connection
        self.paperColumns = paperColumns
        self.characterSet = characterSet
        self.serialNumber = serialNumber
        self.cardPaymentCode = cardPaymentCode
    }
}

#if DEBUG
public extension DeviceConfiguration {
    static let previewList = [
        DeviceConfiguration(
            id: UUID(), name: "Stampante Cucina", kind: "receipt_printer",
            driver: "epson_epos", host: "192.168.1.50", department: "cucina", active: true
        ),
        DeviceConfiguration(
            id: UUID(), name: "Stampante Bar", kind: "receipt_printer",
            driver: "epson_epos", host: "192.168.1.51", department: "bar", active: true
        ),
        DeviceConfiguration(
            id: UUID(), name: "Cassetto contanti", kind: "cash_drawer",
            driver: "epson_epos", host: "192.168.1.50", department: nil, active: true
        ),
    ]
}
#endif
