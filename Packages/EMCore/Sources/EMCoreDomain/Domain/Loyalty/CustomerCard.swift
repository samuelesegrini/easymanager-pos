public import Foundation

/// Quello che il locale sa di un cliente (`customer_card`, `00054`).
public struct CustomerCard: Codable, Sendable, Equatable {
    public let customerId: UUID
    public let name: String
    public let note: String?
    public let tags: [String]
    /// Dati sulla salute: ci sono solo con il consenso del cliente.
    public let allergies: String?
    public let allergiesConsentAt: Date?
    public let visits: Int
    public let lastVisit: Date?
    /// Quanto hanno incassato i suoi tavoli.
    public let spentCents: Int
    public let noShows: Int
    /// I piatti che ordina di più, fino a cinque.
    public let favourites: [String]

    public init(
        customerId: UUID, name: String, note: String? = nil, tags: [String] = [],
        allergies: String? = nil, allergiesConsentAt: Date? = nil, visits: Int = 0,
        lastVisit: Date? = nil, spentCents: Int = 0, noShows: Int = 0, favourites: [String] = []
    ) {
        self.customerId = customerId
        self.name = name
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
