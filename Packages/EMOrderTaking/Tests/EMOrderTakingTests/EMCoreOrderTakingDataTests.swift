import Foundation
import Testing
import EMCoreDomain
import EMCore
@testable import EMOrderTaking

/// Gli adapter su EMCore della presa comanda: una lettura coerente per il
/// catalogo, e il vocabolario della feature davanti a un backend che non c'è.
@Suite("EMCoreOrderCatalogData / EMCoreOrderSessionData")
struct EMCoreOrderTakingDataTests {
    /// Il catalogo arriva da ``MenuCatalog/orderingCatalog()``, non da sei
    /// letture cucite qui: fosse un fan-out, ogni altra persistenza dovrebbe
    /// rispondere di nuovo alla domanda «cosa contiene un catalogo completo».
    @Test("Il catalogo passa dalla lettura coerente e traduce il fallimento")
    func catalogUsesTheCoherentReadAndTranslates() async {
        let catalog = EMCoreOrderCatalogData(menu: EMCoreClient.unavailable.menu)

        do {
            _ = try await catalog.snapshot()
            Issue.record("la lettura doveva fallire")
        } catch {
            #expect(error == .unavailable)
        }
    }

    @Test("Aprire un ordine su un backend assente è non inviato, non incerto")
    func openingAnOrderWithoutABackendIsNotSent() async {
        let session = EMCoreOrderSessionData(
            orders: EMCoreClient.unavailable.orders,
            menu: EMCoreClient.unavailable.menu
        )

        do {
            _ = try await session.openOrder(tableID: UUID(), covers: 2, waiterID: nil)
            Issue.record("l'apertura doveva fallire")
        } catch {
            #expect(error == .unavailable)
            #expect(error != .mutationMayHaveCommitted)
        }
    }
}
