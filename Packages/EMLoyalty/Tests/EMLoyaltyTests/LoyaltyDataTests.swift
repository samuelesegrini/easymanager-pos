import Foundation
import Testing
import EMCoreDomain
import EMCore
import EMCoreTesting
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

/// L'adapter su EMCore è il punto in cui il vocabolario cambia proprietario.
@Suite("EMCoreLoyaltyData: traduzione dei fallimenti")
struct EMCoreLoyaltyDataFailureTests {
    private let data = EMCoreLoyaltyData(loyalty: EMCoreClient.unavailable.loyalty)

    @Test("Un backend irraggiungibile diventa .unavailable, non un errore EMCore")
    func unreachableBackendBecomesFeatureVocabulary() async {
        do {
            _ = try await data.overview()
            Issue.record("la lettura doveva fallire")
        } catch {
            #expect(error == .unavailable("unavailable"))
            #expect(error.mutationDisposition == .notSent)
        }
    }

    /// Riscattare punti muove valore: se l'esito fosse riportato come un
    /// fallimento qualunque, un riscatto andato a buon fine si ripeterebbe.
    @Test("Un riscatto non partito è esplicitamente non inviato")
    func redeemReportsItsDisposition() async {
        do {
            _ = try await data.redeem(customerID: UUID(), points: 100)
            Issue.record("il riscatto doveva fallire")
        } catch {
            #expect(error.mutationDisposition == .notSent)
        }
    }
}

/// Prima di `EMCoreTesting` questo adapter si poteva provare **solo** sul
/// fallimento: le facade di EMCore non si costruiscono da fuori, e l'unico
/// client disponibile diceva di no a tutto. La lettura coerente — clienti,
/// impostazioni e saldi insieme — restava verificabile solo contro un server.
@Suite("EMCoreLoyaltyData: la lettura coerente")
struct EMCoreLoyaltyDataSuccessTests {
    @Test("La panoramica arriva intera dal client scritto")
    func theOverviewArrivesWholeFromAScriptedClient() async throws {
        let expected = LoyaltyOverview(
            customers: CustomerPoints.previewList,
            settings: .standard,
            openBalances: []
        )
        let client = EMCoreClient.scripted(EMCoreScript(loyaltyOverview: expected))
        let data = EMCoreLoyaltyData(loyalty: client.loyalty)

        let loaded = try await data.overview()

        #expect(loaded.customers == expected.customers)
        #expect(loaded.settings == expected.settings)
    }

    /// E il modello della feature, sopra lo stesso client, mostra quei clienti.
    @Test("Il modello clienti si riempie senza un backend")
    func theCustomerModelFillsWithoutABackend() async {
        let client = EMCoreClient.scripted(EMCoreScript(loyaltyOverview: LoyaltyOverview(
            customers: CustomerPoints.previewList,
            settings: .standard,
            openBalances: []
        )))
        let model = await LoyaltyModel(data: EMCoreLoyaltyData(loyalty: client.loyalty))

        await model.load()

        #expect(await !model.customers.isEmpty)
    }
}
