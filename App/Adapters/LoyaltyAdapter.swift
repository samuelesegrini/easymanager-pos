import Foundation
import EMCoreDomain
import EMLoyalty

/// La fidelizzazione di EMCore vista dal pacchetto clienti e punti.
struct EMCoreLoyaltyData: LoyaltyData {
    let loyalty: Loyalty

    func overview() async throws(LoyaltyDataFailure) -> EMLoyalty.LoyaltyOverview {
        try await LoyaltyDataFailure.translating { EMLoyalty.LoyaltyOverview(try await loyalty.overview()) }
    }

    func settings() async throws(LoyaltyDataFailure) -> EMLoyalty.LoyaltySettings {
        try await LoyaltyDataFailure.translating { EMLoyalty.LoyaltySettings(try await loyalty.settings()) }
    }

    func saveSettings(centsPerPoint: Int, pointValueCents: Int) async throws(LoyaltyDataFailure) {
        try await LoyaltyDataFailure.translating {
            try await loyalty.saveSettings(centsPerPoint: centsPerPoint, pointValueCents: pointValueCents)
        }
    }

    func byCard(_ code: String) async throws(LoyaltyDataFailure) -> EMLoyalty.CustomerPoints? {
        try await LoyaltyDataFailure.translating { try await loyalty.byCard(code).map(EMLoyalty.CustomerPoints.init) }
    }

    func byID(_ id: UUID) async throws(LoyaltyDataFailure) -> EMLoyalty.CustomerPoints? {
        try await LoyaltyDataFailure.translating { try await loyalty.byId(id).map(EMLoyalty.CustomerPoints.init) }
    }

    func createCustomer(
        name: String, contact: String?, cardCode: String?
    ) async throws(LoyaltyDataFailure) -> UUID {
        try await LoyaltyDataFailure.translating {
            try await loyalty.createCustomer(name: name, contact: contact, cardCode: cardCode)
        }
    }

    func redeem(customerID: UUID, points: Int) async throws(LoyaltyDataFailure) -> Int {
        try await LoyaltyDataFailure.translating { try await loyalty.redeem(customerId: customerID, points: points) }
    }

    func exportCustomer(id: UUID) async throws(LoyaltyDataFailure) -> String {
        try await LoyaltyDataFailure.translating { try await loyalty.exportCustomer(id: id) }
    }

    func eraseCustomer(id: UUID) async throws(LoyaltyDataFailure) {
        try await LoyaltyDataFailure.translating { try await loyalty.eraseCustomer(id: id) }
    }
}

extension LoyaltyDataFailure: EMCorePersistenceFailure {}

extension EMLoyalty.CustomerOpenBalance {
    init(_ value: EMCoreDomain.CustomerOpenBalance) {
        self.init(
            customerId: value.customerId,
            name: value.name,
            cardCode: value.cardCode,
            chargedCents: value.chargedCents,
            paidCents: value.paidCents,
            balanceCents: value.balanceCents,
            oldestAt: value.oldestAt,
            ordersCount: value.ordersCount
        )
    }
}

extension EMLoyalty.CustomerPoints {
    init(_ value: EMCoreDomain.CustomerPoints) {
        self.init(
            customerId: value.customerId,
            name: value.name,
            cardCode: value.cardCode,
            contact: value.contact,
            punti: value.punti
        )
    }
}

extension EMLoyalty.LoyaltyOverview {
    init(_ value: EMCoreDomain.LoyaltyOverview) {
        self.init(
            customers: value.customers.map { EMLoyalty.CustomerPoints($0) },
            openBalances: value.openBalances.map { EMLoyalty.CustomerOpenBalance($0) },
            settings: EMLoyalty.LoyaltySettings(value.settings)
        )
    }
}

extension EMLoyalty.LoyaltySettings {
    init(_ value: EMCoreDomain.LoyaltySettings) {
        self.init(
            centsPerPoint: value.centsPerPoint,
            pointValueCents: value.pointValueCents
        )
    }
}

