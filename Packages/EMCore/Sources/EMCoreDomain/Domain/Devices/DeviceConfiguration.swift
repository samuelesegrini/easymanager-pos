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

    public init(
        id: UUID,
        name: String,
        kind: String,
        driver: String,
        host: String,
        department: String?,
        active: Bool
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.driver = driver
        self.host = host
        self.department = department
        self.active = active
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
