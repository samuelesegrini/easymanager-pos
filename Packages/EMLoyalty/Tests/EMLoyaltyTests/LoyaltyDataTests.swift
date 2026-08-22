import Foundation
import Testing
import EMCore
@testable import EMLoyalty

private struct AlternateLoyaltyData: LoyaltyData {
    let value: LoyaltyOverview

    func overview() async throws(LoyaltyDataFailure) -> LoyaltyOverview { value }
    func settings() async throws(LoyaltyDataFailure) -> LoyaltySettings { value.settings }
    func saveSettings(
        centsPerPoint: Int, pointValueCents: Int
    ) async throws(LoyaltyDataFailure) {}
    func suspendedOrders(customerID: UUID) async throws(LoyaltyDataFailure) -> [Order] { [] }
    func byCard(_ code: String) async throws(LoyaltyDataFailure) -> CustomerPoints? { nil }
    func byID(_ id: UUID) async throws(LoyaltyDataFailure) -> CustomerPoints? { nil }
    func createCustomer(
        name: String, contact: String?, cardCode: String?
    ) async throws(LoyaltyDataFailure) -> UUID { UUID() }
    func redeem(customerID: UUID, points: Int) async throws(LoyaltyDataFailure) -> Int { 0 }
}

@MainActor @Test func loyaltyLoadsOneOverviewFromAlternateAdapter() async {
    let overview = LoyaltyOverview(customers: [], settings: .standard, openBalances: [])
    let model = LoyaltyModel(data: AlternateLoyaltyData(value: overview))

    await model.load()

    #expect(model.customers == overview.customers)
    #expect(model.settings == overview.settings)
    #expect(model.openBalances == overview.openBalances)
}
