public import Foundation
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

    /// I clienti cancellati e quelli esportati, nell'ordine in cui è successo.
    public private(set) var erasedCustomers: [UUID] = []
    public private(set) var exportedCustomers: [UUID] = []

    /// Le schede dei clienti; chi non c'è ne ha una vuota.
    public private(set) var profiles: [UUID: CustomerProfile] = [:]
    public func setProfile(_ profile: CustomerProfile) { profiles[profile.customerId] = profile }

    public var failure: LoyaltyDataFailure?

    public init(
        overview: LoyaltyOverview = LoyaltyOverview(
            customers: [], openBalances: [], settings: .standard
        ),
        settings: LoyaltySettings = .standard,
        customers: [CustomerPoints] = [],
        cards: [String: UUID] = [:],
        failure: LoyaltyDataFailure? = nil
    ) {
        self.overviewValue = overview
        self.settingsValue = settings
        self.customers = Dictionary(uniqueKeysWithValues: customers.map { ($0.id, $0) })
        self.cards = cards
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
        public func exportCustomer(id: UUID) async throws(LoyaltyDataFailure) -> String {
            try await store.export(id: id)
        }
        public func eraseCustomer(id: UUID) async throws(LoyaltyDataFailure) {
            try await store.erase(id: id)
        }
        public func profile(customerID: UUID) async throws(LoyaltyDataFailure) -> CustomerProfile? {
            try await store.readProfile(customerID)
        }
        public func saveProfile(
            customerID: UUID, note: String, tags: [String], allergies: String, consent: Bool
        ) async throws(LoyaltyDataFailure) {
            try await store.saveProfile(
                customerID, note: note, tags: tags, allergies: allergies, consent: consent)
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
    func export(id: UUID) throws(LoyaltyDataFailure) -> String {
        try guardFailure()
        guard let customer = customers[id] else { throw .rejected("23503") }
        exportedCustomers.append(id)
        return "{\"nome\": \"\(customer.name)\"}"
    }
    /// Toglie il cliente dall'elenco e dalle tessere, come fa il database.
    func erase(id: UUID) throws(LoyaltyDataFailure) {
        try guardFailure()
        guard customers.removeValue(forKey: id) != nil else { throw .rejected("23503") }
        erasedCustomers.append(id)
        profiles[id] = nil
        cards = cards.filter { $0.value != id }
        overviewValue = LoyaltyOverview(
            customers: overviewValue.customers.filter { $0.id != id },
            openBalances: overviewValue.openBalances,
            settings: overviewValue.settings
        )
    }
    func readProfile(_ id: UUID) throws(LoyaltyDataFailure) -> CustomerProfile? {
        try guardFailure()
        guard customers[id] != nil else { return nil }
        return profiles[id] ?? CustomerProfile(customerId: id)
    }
    /// Le stesse regole del database: niente allergie nuove senza consenso.
    func saveProfile(
        _ id: UUID, note: String, tags: [String], allergies: String, consent: Bool
    ) throws(LoyaltyDataFailure) {
        try guardFailure()
        guard customers[id] != nil else { throw .rejected("23503") }
        let old = profiles[id] ?? CustomerProfile(customerId: id)
        let text = allergies.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty || text == old.allergies || consent else { throw .backend("EMCON") }
        profiles[id] = CustomerProfile(
            customerId: id, note: note.isEmpty ? nil : note, tags: tags,
            allergies: text.isEmpty ? nil : text,
            allergiesConsentAt: text.isEmpty ? nil : text == old.allergies ? old.allergiesConsentAt : Date(),
            visits: old.visits, lastVisit: old.lastVisit, spentCents: old.spentCents,
            noShows: old.noShows, favourites: old.favourites)
    }
    /// Riscatta, e restituisce i punti rimasti.
    func redeem(customerID: UUID, points: Int) throws(LoyaltyDataFailure) -> Int {
        try guardFailure()
        redemptions.append((customerID, points))
        guard let cliente = customers[customerID] else { return 0 }
        return max(0, cliente.punti - points)
    }
}
