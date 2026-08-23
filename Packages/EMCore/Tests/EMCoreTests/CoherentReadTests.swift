import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

/// Le letture coerenti sono le uniche operazioni delle facade che fanno
/// qualcosa oltre a inoltrare: assemblano un valore che il chiamante non deve
/// più mettere insieme da sé. Sono quindi le uniche che vale la pena guidare da
/// un adapter scritto, invece che contro un server.
@Suite("Letture coerenti")
struct CoherentReadTests {
    private let unavailable = EMCoreError.connectivity(
        ConnectivityFailure(disposition: .notSent, diagnosticCode: "unavailable")
    )

    // MARK: - Menù

    private var catalog: OrderingCatalog {
        OrderingCatalog(
            categories: MenuCategory.previewList,
            items: MenuItem.previewList,
            priceLists: [PriceList(id: UUID(), name: "Pranzo")],
            comboGroups: [ComboGroup(id: UUID(), menuItemId: MenuItem.previewList[0].id,
                                     name: "Contorno")],
            comboOptions: [],
            devices: DeviceConfiguration.previewList
        )
    }

    @Test("Il catalogo d'ordinazione arriva intero da una chiamata sola")
    func orderingCatalogArrivesWhole() async throws {
        let expected = catalog
        let menu = MenuCatalog(backend: ScriptedBackend(orderingCatalog: expected))

        let loaded = try await menu.orderingCatalog()

        #expect(loaded.categories == expected.categories)
        #expect(loaded.items == expected.items)
        #expect(loaded.priceLists == expected.priceLists)
        #expect(loaded.comboGroups == expected.comboGroups)
        #expect(loaded.devices == expected.devices)
    }

    @Test("Senza backend il catalogo fallisce tipizzato, non a metà")
    func orderingCatalogFailsWholeOrNotAtAll() async {
        let menu = MenuCatalog(backend: ScriptedBackend())
        do {
            _ = try await menu.orderingCatalog()
            Issue.record("la lettura doveva fallire")
        } catch {
            #expect(error == unavailable)
        }
    }

    // MARK: - Magazzino

    @Test("L'inventario risponde con giacenze, scadenze, spesa e costi insieme")
    func inventoryOverviewCarriesEveryPart() async throws {
        let expected = InventoryOverview(stock: [], expiring: [], shopping: [], costs: [])
        let inventory = Inventory(backend: ScriptedBackend(inventoryOverview: expected))

        #expect(try await inventory.overview() == expected)
    }

    // MARK: - Fedeltà

    /// La regola che il progetto aveva già scelto: se i saldi aperti non
    /// arrivano, l'anagrafica clienti si mostra lo stesso. Una lettura coerente
    /// non deve trasformarsi in un tutto-o-niente più severo di prima.
    @Test("La fedeltà risponde con clienti, impostazioni e saldi insieme")
    func loyaltyOverviewCarriesEveryPart() async throws {
        let expected = LoyaltyOverview(
            customers: CustomerPoints.previewList,
            settings: LoyaltySettings(centsPerPoint: 100, pointValueCents: 5),
            openBalances: []
        )
        let loyalty = Loyalty(backend: ScriptedBackend(loyaltyOverview: expected))

        let loaded = try await loyalty.overview()
        #expect(loaded.customers == expected.customers)
        #expect(loaded.settings == expected.settings)
    }

    // MARK: - Prenotazioni

    @Test("L'agenda risponde con prenotazioni e stato dei tavoli insieme")
    func reservationAgendaCarriesEveryPart() async throws {
        let expected = ReservationAgenda(reservations: [], tables: TableStatus.previewMix)
        let reservations = Reservations(backend: ScriptedBackend(agenda: expected))

        #expect(try await reservations.agenda(day: Date(timeIntervalSince1970: 0)) == expected)
    }

    // MARK: - Conto

    @Test("Il conto arriva con le sue righe, in una lettura sola")
    func billArrivesWithItsLines() async throws {
        let order = try EMJSON.decoder.decode(Order.self, from: Data("""
        {
          "id":"3fef3958-8d71-4712-ba2b-432c399a4966",
          "table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
          "channel":"sala","covers":4,"cover_charge_cents":200,
          "waiter_id":null,"price_list_id":null,"status":"aperto",
          "settled_customer_id":null,"opened_at":"2026-08-06T07:42:17+00:00",
          "closed_at":null,"discount_cents":0,"tip_cents":0
        }
        """.utf8))
        let expected = OrderBill(order: order, lines: [])
        let orders = Orders(backend: ScriptedBackend(bill: expected))

        #expect(try await orders.bill(orderID: order.id) == expected)
    }

    // MARK: - Sala

    @Test("La sala emette lo snapshot autorevole come aggiornamento corrente")
    func floorUpdatesEmitTheAuthoritativeSnapshot() async {
        let expected = TableSnapshot(rooms: [.previewSala], tables: TableStatus.previewMix)
        let tables = Tables(backend: ScriptedBackend(floorSnapshot: expected))

        var updates: [ResourceUpdate<TableSnapshot, EMCoreError>] = []
        for await update in tables.floorUpdates() { updates.append(update) }

        #expect(updates == [.current(expected)])
    }
}
