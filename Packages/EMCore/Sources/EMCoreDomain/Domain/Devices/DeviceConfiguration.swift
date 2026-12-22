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
        lrcMode: String? = nil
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
