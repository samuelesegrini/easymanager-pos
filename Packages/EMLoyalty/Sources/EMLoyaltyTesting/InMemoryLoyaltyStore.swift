public import Foundation
public import EMCoreDomain
public import EMLoyalty

/// Una raccolta punti che tiene tutto in memoria.
///
/// L'adapter deterministico del pacchetto, spedito invece che nascosto: chi
/// integra EMLoyalty prova il proprio flusso senza un database, e le preview
/// mostrano la schermata piena invece di una che le somiglia.
public actor InMemoryLoyaltyStore {
    public private(set) var overviewValue: LoyaltyOverview
    public private(set) var settingsValue: LoyaltySettings
    public private(set) var customers: [UUID: CustomerPoints]
    public private(set) var cards: [String: UUID]
    public private(set) var suspended: [UUID: [Order]]

    /// Le tessere create e i punti riscattati, per chi vuole chiedere non solo
    /// com'è finita ma cosa è stato scritto.
    public private(set) var createdCustomers: [(name: String, cardCode: String?)] = []
    public private(set) var redemptions: [(customerID: UUID, points: Int)] = []
    /// Le impostazioni salvate, come sono state chieste.
    ///
    /// `LoyaltySettings` non si costruisce da fuori EMCore — non ha un `init`
    /// pubblico — quindi il doppio registra i valori invece di fabbricare il
    /// valore, che è anche ciò che un test vuole controllare.
    public private(set) var savedSettings: [(centsPerPoint: Int, pointValueCents: Int)] = []

    public var failure: LoyaltyDataFailure?

    public init(
        overview: LoyaltyOverview = LoyaltyOverview(
            customers: [], settings: .standard, openBalances: []
        ),
        settings: LoyaltySettings = .standard,
        customers: [CustomerPoints] = [],
        cards: [String: UUID] = [:],
        suspended: [UUID: [Order]] = [:],
        failure: LoyaltyDataFailure? = nil
    ) {
        self.overviewValue = overview
        self.settingsValue = settings
        self.customers = Dictionary(uniqueKeysWithValues: customers.map { ($0.id, $0) })
        self.cards = cards
        self.suspended = suspended
        self.failure = failure
    }

    /// Fa fallire ogni operazione successiva, per disegnare lo stato di errore.
    public func fail(with failure: LoyaltyDataFailure?) { self.failure = failure }

    private func guardFailure() throws(LoyaltyDataFailure) {
        if let failure { throw failure }
    }

    /// La superficie pronta da iniettare.
    public var data: any LoyaltyData { Superficie(store: self) }
}

extension InMemoryLoyaltyStore {
    public struct Superficie: LoyaltyData {
        let store: InMemoryLoyaltyStore

        public func overview() async throws(LoyaltyDataFailure) -> LoyaltyOverview {
            try await store.readOverview()
        }
        public func settings() async throws(LoyaltyDataFailure) -> LoyaltySettings {
            try await store.readSettings()
        }
        public func saveSettings(
            centsPerPoint: Int, pointValueCents: Int
        ) async throws(LoyaltyDataFailure) {
            try await store.save(centsPerPoint: centsPerPoint, pointValueCents: pointValueCents)
        }
        public func suspendedOrders(
            customerID: UUID
        ) async throws(LoyaltyDataFailure) -> [Order] {
            try await store.readSuspended(customerID: customerID)
        }
        public func byCard(_ code: String) async throws(LoyaltyDataFailure) -> CustomerPoints? {
            try await store.lookup(card: code)
        }
        public func byID(_ id: UUID) async throws(LoyaltyDataFailure) -> CustomerPoints? {
            try await store.lookup(id: id)
        }
        public func createCustomer(
            name: String, contact: String?, cardCode: String?
        ) async throws(LoyaltyDataFailure) -> UUID {
            try await store.create(name: name, contact: contact, cardCode: cardCode)
        }
        public func redeem(
            customerID: UUID, points: Int
        ) async throws(LoyaltyDataFailure) -> Int {
            try await store.redeem(customerID: customerID, points: points)
        }
    }

    func readOverview() throws(LoyaltyDataFailure) -> LoyaltyOverview {
        try guardFailure()
        return overviewValue
    }
    func readSettings() throws(LoyaltyDataFailure) -> LoyaltySettings {
        try guardFailure()
        return settingsValue
    }
    func save(centsPerPoint: Int, pointValueCents: Int) throws(LoyaltyDataFailure) {
        try guardFailure()
        savedSettings.append((centsPerPoint, pointValueCents))
    }
    func readSuspended(customerID: UUID) throws(LoyaltyDataFailure) -> [Order] {
        try guardFailure()
        return suspended[customerID] ?? []
    }
    func lookup(card: String) throws(LoyaltyDataFailure) -> CustomerPoints? {
        try guardFailure()
        guard let id = cards[card] else { return nil }
        return customers[id]
    }
    func lookup(id: UUID) throws(LoyaltyDataFailure) -> CustomerPoints? {
        try guardFailure()
        return customers[id]
    }
    func create(
        name: String, contact: String?, cardCode: String?
    ) throws(LoyaltyDataFailure) -> UUID {
        try guardFailure()
        let id = UUID()
        createdCustomers.append((name, cardCode))
        if let cardCode { cards[cardCode] = id }
        return id
    }
    /// Riscatta, e restituisce i punti rimasti.
    func redeem(customerID: UUID, points: Int) throws(LoyaltyDataFailure) -> Int {
        try guardFailure()
        redemptions.append((customerID, points))
        guard let cliente = customers[customerID] else { return 0 }
        return max(0, cliente.punti - points)
    }
}
