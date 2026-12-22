public import Foundation

public struct StationCredentials: Sendable, Equatable {
    public let email: String
    public let password: String

    public init(email: String, password: String) {
        self.email = email
        self.password = password
    }
}

package protocol StationSessionBackend: Sendable {
    func restore() async throws(EMCoreError) -> Station
    func configure(_ credentials: StationCredentials) async throws(EMCoreError) -> Station
    func verifyPIN(staffID: UUID, pin: String) async throws(EMCoreError) -> Bool
    func endShift() async throws(EMCoreError)
    func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws(EMCoreError)
    func minimumAppVersion() async throws(EMCoreError) -> AppVersion
}

/// Authentication and station lifecycle for one host session.
public struct StationSession: Sendable {
    private let backend: any StationSessionBackend

    package init(backend: any StationSessionBackend) {
        self.backend = backend
    }

    public func restore() async throws(EMCoreError) -> Station {
        try await backend.restore()
    }

    public func configure(
        _ credentials: StationCredentials
    ) async throws(EMCoreError) -> Station {
        try await backend.configure(credentials)
    }

    public func verifyPIN(
        staffID: UUID,
        pin: String
    ) async throws(EMCoreError) -> Bool {
        try await backend.verifyPIN(staffID: staffID, pin: pin)
    }

    /// Chiude il turno aperto sulla postazione (`end_staff_session`).
    ///
    /// Dalla migrazione `00036` un PIN corretto apre un turno lato server, e le
    /// operazioni sensibili prendono la persona da lì. Chiuderlo a fine turno
    /// impedisce che un iPad lasciato sul bancone agisca a nome di chi se n'è
    /// andato.
    public func endShift() async throws(EMCoreError) {
        try await backend.endShift()
    }

    /// La versione più vecchia dell'app che questo database regge
    /// (`app_requirements`, migrazione `00049`).
    public func minimumAppVersion() async throws(EMCoreError) -> AppVersion {
        try await backend.minimumAppVersion()
    }

    public func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws(EMCoreError) {
        try await backend.updateFeedback(
            soundEnabled: soundEnabled,
            hapticsEnabled: hapticsEnabled,
            volume: volume
        )
    }
}
