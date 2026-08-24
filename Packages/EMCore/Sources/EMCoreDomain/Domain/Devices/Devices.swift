public import Foundation

package protocol DevicesBackend: Sendable {
    func devices() async throws(EMCoreError) -> [DeviceConfiguration]
    func save(_ device: DeviceConfiguration) async throws(EMCoreError)
    func delete(id: UUID) async throws(EMCoreError)
}

/// Configured hardware reads and administration.
public struct Devices: Sendable {
    private let backend: any DevicesBackend

    package init(backend: any DevicesBackend) {
        self.backend = backend
    }

    /// Tutti i dispositivi configurati, attivi e no.
    ///
    /// Erano due letture che differivano per un filtro. Quale sottoinsieme
    /// serve lo sa il chiamante — l'amministrazione li vuole tutti, una
    /// postazione operativa solo gli attivi — e ``DeviceConfiguration/active``
    /// glielo dice.
    public func devices() async throws(EMCoreError) -> [DeviceConfiguration] {
        try await backend.devices()
    }


    public func save(_ device: DeviceConfiguration) async throws(EMCoreError) {
        try await backend.save(device)
    }

    public func delete(id: UUID) async throws(EMCoreError) {
        try await backend.delete(id: id)
    }
}
