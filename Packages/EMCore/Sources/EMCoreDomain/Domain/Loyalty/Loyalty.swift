public import Foundation

public struct LoyaltyOverview: Sendable, Equatable {
    public let customers: [CustomerPoints]
    public let settings: LoyaltySettings
    public let openBalances: [CustomerOpenBalance]

    public init(
        customers: [CustomerPoints],
        settings: LoyaltySettings,
        openBalances: [CustomerOpenBalance]
    ) {
        self.customers = customers
        self.settings = settings
        self.openBalances = openBalances
    }
}

package protocol LoyaltyBackend: Sendable {
    func overview() async throws(EMCoreError) -> LoyaltyOverview
    func byCard(_ code: String) async throws(EMCoreError) -> CustomerPoints?
    func byId(_ id: UUID) async throws(EMCoreError) -> CustomerPoints?
    func saveSettings(centsPerPoint: Int, pointValueCents: Int) async throws(EMCoreError)
    func settings() async throws(EMCoreError) -> LoyaltySettings
    func createCustomer(
        name: String,
        contact: String?,
        cardCode: String?
    ) async throws(EMCoreError) -> UUID
    func redeem(customerId: UUID, points: Int) async throws(EMCoreError) -> Int
    func redeemAsPayment(
        customerId: UUID,
        orderId: UUID,
        points: Int,
        staffId: UUID?
    ) async throws(EMCoreError) -> Int
    func openBalances() async throws(EMCoreError) -> [CustomerOpenBalance]
    func suspendedOrders(customerId: UUID) async throws(EMCoreError) -> [Order]
    func exportCustomer(id: UUID) async throws(EMCoreError) -> String
    func eraseCustomer(id: UUID) async throws(EMCoreError)
    func card(customerId: UUID) async throws(EMCoreError) -> CustomerCard?
    func saveProfile(
        customerId: UUID, note: String, tags: [String], allergies: String, consent: Bool
    ) async throws(EMCoreError)
}

/// Loyalty register, rules, lookup, and redemption.
public struct Loyalty: Sendable {
    private let backend: any LoyaltyBackend

    package init(backend: any LoyaltyBackend) {
        self.backend = backend
    }

    public func overview() async throws(EMCoreError) -> LoyaltyOverview {
        try await backend.overview()
    }

    public func byCard(_ code: String) async throws(EMCoreError) -> CustomerPoints? {
        try await backend.byCard(code)
    }

    public func byId(_ id: UUID) async throws(EMCoreError) -> CustomerPoints? {
        try await backend.byId(id)
    }

    public func saveSettings(
        centsPerPoint: Int,
        pointValueCents: Int
    ) async throws(EMCoreError) {
        try await backend.saveSettings(
            centsPerPoint: centsPerPoint,
            pointValueCents: pointValueCents
        )
    }

    public func settings() async throws(EMCoreError) -> LoyaltySettings {
        try await backend.settings()
    }

    @discardableResult
    public func createCustomer(
        name: String,
        contact: String?,
        cardCode: String?
    ) async throws(EMCoreError) -> UUID {
        try await backend.createCustomer(
            name: name,
            contact: contact,
            cardCode: cardCode
        )
    }

    public func redeem(
        customerId: UUID,
        points: Int
    ) async throws(EMCoreError) -> Int {
        try await backend.redeem(customerId: customerId, points: points)
    }

    public func redeemAsPayment(
        customerId: UUID,
        orderId: UUID,
        points: Int,
        staffId: UUID?
    ) async throws(EMCoreError) -> Int {
        try await backend.redeemAsPayment(
            customerId: customerId,
            orderId: orderId,
            points: points,
            staffId: staffId
        )
    }

    public func openBalances() async throws(EMCoreError) -> [CustomerOpenBalance] {
        try await backend.openBalances()
    }

    public func suspendedOrders(
        customerId: UUID
    ) async throws(EMCoreError) -> [Order] {
        try await backend.suspendedOrders(customerId: customerId)
    }

    /// Tutto quello che il locale sa di un cliente, come testo JSON da
    /// consegnargli (`export_customer`, `00050`). Chiede un turno del titolare e
    /// resta scritto nel registro delle azioni.
    public func exportCustomer(id: UUID) async throws(EMCoreError) -> String {
        try await backend.exportCustomer(id: id)
    }

    /// Rende anonimo un cliente (`erase_customer`, `00050`): non si annulla. I
    /// conti e i punti restano, senza dire di chi erano.
    /// - Throws: ``EMCoreError/backend(_:)`` con codice `EMDEB` se deve ancora
    ///   dei soldi, `EMPRE` se ha una prenotazione da onorare.
    public func eraseCustomer(id: UUID) async throws(EMCoreError) {
        try await backend.eraseCustomer(id: id)
    }

    /// La scheda del cliente: visite, preferenze e allergie.
    public func card(customerId: UUID) async throws(EMCoreError) -> CustomerCard? {
        try await backend.card(customerId: customerId)
    }

    /// Scrive la scheda (cassa e admin, con un turno aperto).
    ///
    /// Le allergie sono dati sulla salute: un testo nuovo vuole `consent`, se no
    /// il database rifiuta con `EMCON`. Testo vuoto cancella anche il consenso.
    public func saveProfile(
        customerId: UUID, note: String, tags: [String], allergies: String, consent: Bool
    ) async throws(EMCoreError) {
        try await backend.saveProfile(
            customerId: customerId, note: note, tags: tags, allergies: allergies, consent: consent)
    }
}
