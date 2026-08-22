public import Foundation

protocol DevicesBackend: Sendable {
    func devices() async throws(EMCoreError) -> [DeviceRow]
    func allDevices() async throws(EMCoreError) -> [DeviceRow]
    func save(_ device: DeviceRow) async throws(EMCoreError)
    func delete(id: UUID) async throws(EMCoreError)
}

/// Configured hardware reads and administration.
public struct Devices: Sendable {
    private let backend: any DevicesBackend

    init(backend: any DevicesBackend) {
        self.backend = backend
    }

    public func devices() async throws(EMCoreError) -> [DeviceRow] {
        try await backend.devices()
    }

    public func allDevices() async throws(EMCoreError) -> [DeviceRow] {
        try await backend.allDevices()
    }

    public func save(_ device: DeviceRow) async throws(EMCoreError) {
        try await backend.save(device)
    }

    public func delete(id: UUID) async throws(EMCoreError) {
        try await backend.delete(id: id)
    }
}
