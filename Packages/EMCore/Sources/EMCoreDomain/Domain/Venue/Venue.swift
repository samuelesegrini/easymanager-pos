/// Quello che il preconto dice del locale.
public struct VenueSettings: Codable, Sendable, Equatable {
    /// Il nome stampato in testa; vuoto se non si vuole.
    public var name: String
    /// Il messaggio in fondo («Grazie e arrivederci»); vuoto se non si vuole.
    public var billFooter: String

    /// Le lunghezze che il database accetta.
    public static let maximumNameLength = 60
    public static let maximumFooterLength = 200

    public init(name: String = "", billFooter: String = "") {
        self.name = name
        self.billFooter = billFooter
    }
}

package protocol VenueBackend: Sendable {
    func settings() async throws(EMCoreError) -> VenueSettings
    func save(_ settings: VenueSettings) async throws(EMCoreError)
}

/// Le impostazioni del locale: le legge ogni postazione, le scrive l'admin.
public struct Venue: Sendable {
    private let backend: any VenueBackend

    package init(backend: any VenueBackend) {
        self.backend = backend
    }

    public func settings() async throws(EMCoreError) -> VenueSettings {
        try await backend.settings()
    }

    public func save(_ settings: VenueSettings) async throws(EMCoreError) {
        try await backend.save(settings)
    }
}
