import Testing
import Foundation
import EMCoreDomain
import EMOrderTaking
import EMOrderTakingTesting

/// L'adapter deterministico, guidato come lo guiderebbe chi integra.
///
/// Fino a ieri questo pacchetto pubblicava due protocolli e nessun adapter con
/// cui provarli: chi lo adottava doveva scriverseli.
@Suite("Doppio in memoria della presa comanda")
struct InMemoryOrderTakingStoreTests {
    @Test("Il catalogo arriva come una lettura sola")
    func theCatalogArrivesAsOneRead() async throws {
        let store = InMemoryOrderTakingStore(
            snapshot: OrderCatalogSnapshot(
                categories: [], items: MenuItem.previewList, devices: [],
                priceLists: [], comboGroups: [], comboOptions: []
            )
        )

        let snapshot = try await store.stores.catalog.snapshot()

        #expect(snapshot.items.count == MenuItem.previewList.count)
    }

    @Test("Aprire un ordine si registra, con coperti e cameriere")
    func openingAnOrderIsRecorded() async throws {
        let store = InMemoryOrderTakingStore()
        let tavolo = UUID(), cameriere = UUID()

        _ = try await store.stores.session.openOrder(
            tableID: tavolo, covers: 4, waiterID: cameriere
        )

        let aperti = await store.openedTables
        #expect(aperti.count == 1)
        #expect(aperti.first?.tableID == tavolo)
        #expect(aperti.first?.covers == 4)
        #expect(aperti.first?.waiterID == cameriere)
    }

    @Test("Il listino assegnato a un ordine si rilegge")
    func theAssignedPriceListReadsBack() async throws {
        let store = InMemoryOrderTakingStore()
        let ordine = UUID(), listino = UUID()

        try await store.stores.session.setOrderPriceList(
            orderID: ordine, priceListID: listino, staffID: nil
        )

        #expect(try await store.stores.session.orderPriceList(orderID: ordine) == listino)
    }

    @Test("Lo stato di errore si disegna senza staccare un cavo")
    func theFailureStateNeedsNoUnpluggedCable() async {
        let store = InMemoryOrderTakingStore(failure: .unavailable)

        await #expect(throws: OrderTakingDataFailure.unavailable) {
            try await store.stores.catalog.snapshot()
        }
    }

    @Test("Il fallimento parla al cameriere, non al diario")
    func theFailureSpeaksToTheWaiter() {
        let incerto = OrderTakingDataFailure.mutationMayHaveCommitted

        #expect(incerto.displayMessage != incerto.diagnosticCode)
        #expect(incerto.displayMessage.contains("incerto"))
    }
}
