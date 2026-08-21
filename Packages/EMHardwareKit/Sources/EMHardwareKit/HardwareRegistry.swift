import Foundation

/// Stato sintetico di un dispositivo, compatibile con le superfici admin esistenti.
public enum DeviceHealth: Sendable, Equatable {
    case ok
    case failing(String)
}

/// Riga diagnostica prodotta da ``HardwareHub``.
public struct HardwareDiagnosticEntry: Sendable, Equatable {
    public var id: HardwareDeviceID
    public var role: HardwareRole
    public var key: String?
    public var endpoint: HardwareEndpoint?
    public var capabilities: Set<HardwareCapability>
    public var status: HardwareStatus

    public init(
        id: HardwareDeviceID,
        role: HardwareRole,
        key: String? = nil,
        endpoint: HardwareEndpoint? = nil,
        capabilities: Set<HardwareCapability>,
        status: HardwareStatus
    ) {
        self.id = id
        self.role = role
        self.key = key
        self.endpoint = endpoint
        self.capabilities = capabilities
        self.status = status
    }
}

/// Snapshot diagnostico coerente dell'hardware configurato.
public struct HardwareDiagnosticSnapshot: Sendable, Equatable {
    public var generatedAt: Date
    public var entries: [HardwareDiagnosticEntry]

    public init(generatedAt: Date = Date(), entries: [HardwareDiagnosticEntry]) {
        self.generatedAt = generatedAt
        self.entries = entries
    }

    public var hasFailures: Bool {
        entries.contains { entry in
            if case .ready = entry.status { return false }
            return true
        }
    }
}

private struct RegisteredDevice: Sendable {
    var key: String?
    var device: any HardwareDevice
}

/// Hub actor per routing, discovery e diagnostica dei dispositivi hardware.
public actor HardwareHub {
    private var printDevices: [String: any PrintDevice] = [:]
    private var fiscalDevice: (any FiscalDevice)?
    private var paymentDevice: (any PaymentDevice)?
    private var scanDevice: (any ScanDevice)?
    private var additionalDevices: [RegisteredDevice] = []

    public init() {}

    public func registerPrintDevice(_ device: any PrintDevice, department: String) {
        printDevices[department] = device
    }

    public func registerFiscalDevice(_ device: any FiscalDevice) {
        fiscalDevice = device
    }

    public func registerPaymentDevice(_ device: any PaymentDevice) {
        paymentDevice = device
    }

    public func registerScanDevice(_ device: any ScanDevice) {
        scanDevice = device
    }

    public func registerDevice(_ device: any HardwareDevice, key: String? = nil) {
        additionalDevices.append(RegisteredDevice(key: key, device: device))
    }

    public func printDevice(department: String) throws -> any PrintDevice {
        guard let device = printDevices[department] else {
            throw HardwareIssue.missingDevice(role: .productionPrint, key: department)
        }
        return device
    }

    public func fiscal() throws -> any FiscalDevice {
        guard let fiscalDevice else {
            throw HardwareIssue.missingDevice(role: .fiscal, key: nil)
        }
        return fiscalDevice
    }

    public func payment() throws -> any PaymentDevice {
        guard let paymentDevice else {
            throw HardwareIssue.missingDevice(role: .payment, key: nil)
        }
        return paymentDevice
    }

    public func scanner() throws -> any ScanDevice {
        guard let scanDevice else {
            throw HardwareIssue.missingDevice(role: .scan, key: nil)
        }
        return scanDevice
    }

    public func diagnosticSnapshot() async -> HardwareDiagnosticSnapshot {
        let devices = registeredDevicesSnapshot()
        let entries = await withTaskGroup(of: HardwareDiagnosticEntry.self) { group in
            for registered in devices {
                group.addTask {
                    let status = await registered.device.status()
                    return HardwareDiagnosticEntry(
                        id: registered.device.id,
                        role: registered.device.role,
                        key: registered.key,
                        endpoint: registered.device.endpoint,
                        capabilities: registered.device.capabilities,
                        status: status
                    )
                }
            }

            var entries: [HardwareDiagnosticEntry] = []
            for await entry in group {
                entries.append(entry)
            }
            return entries.sorted { lhs, rhs in
                if lhs.role.rawValue == rhs.role.rawValue {
                    return (lhs.key ?? lhs.id.rawValue) < (rhs.key ?? rhs.id.rawValue)
                }
                return lhs.role.rawValue < rhs.role.rawValue
            }
        }
        return HardwareDiagnosticSnapshot(entries: entries)
    }

    public func allHealth() async -> [String: DeviceHealth] {
        let printers = printDevices
        return await withTaskGroup(of: (String, DeviceHealth).self) { group in
            for (department, printer) in printers {
                group.addTask {
                    switch await printer.status() {
                    case .ready:
                        return (department, .ok)
                    case .degraded(let issue), .unavailable(let issue):
                        return (department, .failing(issue.displayMessage))
                    }
                }
            }

            var result: [String: DeviceHealth] = [:]
            for await (department, health) in group {
                result[department] = health
            }
            return result
        }
    }

    private func registeredDevicesSnapshot() -> [RegisteredDevice] {
        var devices = additionalDevices
        devices += printDevices.map { RegisteredDevice(key: $0.key, device: $0.value) }
        if let fiscalDevice { devices.append(RegisteredDevice(key: nil, device: fiscalDevice)) }
        if let paymentDevice { devices.append(RegisteredDevice(key: nil, device: paymentDevice)) }
        if let scanDevice { devices.append(RegisteredDevice(key: nil, device: scanDevice)) }
        return devices
    }
}

// MARK: - Legacy bridge while app surfaces migrate to HardwareHub

@available(*, deprecated, renamed: "HardwareHub")
public typealias HardwareRegistry = HardwareHub

public extension HardwareHub {
    @available(*, deprecated, renamed: "registerPrintDevice(_:department:)")
    func registerPrinter(_ printer: any PrintDevice, department: String) {
        registerPrintDevice(printer, department: department)
    }

    @available(*, deprecated, renamed: "registerFiscalDevice(_:)")
    func registerFiscalRegister(_ register: any FiscalDevice) {
        registerFiscalDevice(register)
    }

    @available(*, deprecated, renamed: "registerPaymentDevice(_:)")
    func registerPaymentTerminal(_ terminal: any PaymentDevice) {
        registerPaymentDevice(terminal)
    }

    @available(*, deprecated, renamed: "printDevice(department:)")
    func receiptPrinter(department: String) throws -> any PrintDevice {
        try printDevice(department: department)
    }

    @available(*, deprecated, renamed: "fiscal()")
    func fiscalRegister() throws -> any FiscalDevice {
        try fiscal()
    }

    @available(*, deprecated, renamed: "payment()")
    func paymentTerminal() throws -> any PaymentDevice {
        try payment()
    }
}
