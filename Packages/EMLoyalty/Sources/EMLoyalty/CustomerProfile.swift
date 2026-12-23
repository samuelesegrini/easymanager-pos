public import Foundation

/// Quello che il locale ricorda di un cliente oltre ai punti.
public struct CustomerProfile: Sendable, Equatable, Identifiable {
    public let customerId: UUID
    public let note: String?
    /// Etichette libere, per esempio «abituale».
    public let tags: [String]
    /// Dati sulla salute: ci sono solo con il consenso del cliente.
    public let allergies: String?
    public let allergiesConsentAt: Date?
    public let visits: Int
    public let lastVisit: Date?
    /// Quanto hanno incassato i suoi tavoli, in centesimi.
    public let spentCents: Int
    public let noShows: Int
    /// I piatti che ordina di più.
    public let favourites: [String]

    public var id: UUID { customerId }

    public init(
        customerId: UUID, note: String? = nil, tags: [String] = [], allergies: String? = nil,
        allergiesConsentAt: Date? = nil, visits: Int = 0, lastVisit: Date? = nil,
        spentCents: Int = 0, noShows: Int = 0, favourites: [String] = []
    ) {
        self.customerId = customerId
        self.note = note
        self.tags = tags
        self.allergies = allergies
        self.allergiesConsentAt = allergiesConsentAt
        self.visits = visits
        self.lastVisit = lastVisit
        self.spentCents = spentCents
        self.noShows = noShows
        self.favourites = favourites
    }
}
