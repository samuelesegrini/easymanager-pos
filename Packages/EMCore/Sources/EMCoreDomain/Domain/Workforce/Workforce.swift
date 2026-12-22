public import Foundation

package protocol WorkforceBackend: Sendable {
    func allStaff() async throws(EMCoreError) -> [Staff]
    func createStaff(
        name: String,
        pin: String,
        permissions: [String]
    ) async throws(EMCoreError) -> UUID
    func setPin(staffId: UUID, pin: String) async throws(EMCoreError)
    func updateStaff(
        id: UUID,
        name: String,
        permissions: [String],
        active: Bool
    ) async throws(EMCoreError)
    func actionLog(from: Date, to: Date) async throws(EMCoreError) -> [ActionLogEntry]
}

/// Workforce administration and active-staff selection.
public struct Workforce: Sendable {
    private let backend: any WorkforceBackend

    package init(backend: any WorkforceBackend) {
        self.backend = backend
    }

    /// Tutto il personale, attivo e no.
    ///
    /// Come per i dispositivi: era una seconda lettura per un filtro, e chi
    /// chiama sa quale gli serve — ``Staff/active`` glielo dice.
    public func allStaff() async throws(EMCoreError) -> [Staff] {
        try await backend.allStaff()
    }

    @discardableResult
    public func createStaff(
        name: String,
        pin: String,
        permissions: [String] = []
    ) async throws(EMCoreError) -> UUID {
        try await backend.createStaff(name: name, pin: pin, permissions: permissions)
    }

    public func setPin(staffId: UUID, pin: String) async throws(EMCoreError) {
        try await backend.setPin(staffId: staffId, pin: pin)
    }

    public func updateStaff(
        id: UUID,
        name: String,
        permissions: [String],
        active: Bool
    ) async throws(EMCoreError) {
        try await backend.updateStaff(
            id: id,
            name: name,
            permissions: permissions,
            active: active
        )
    }

    /// Il registro delle azioni sensibili fra due istanti, dal più recente (al
    /// massimo mille righe). Solo per la postazione admin: le altre ricevono
    /// `42501`.
    public func actionLog(from: Date, to: Date) async throws(EMCoreError) -> [ActionLogEntry] {
        try await backend.actionLog(from: from, to: to)
    }

}
