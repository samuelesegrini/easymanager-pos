import Testing
import Foundation
@testable import EMCore

@Suite("MenuRepository — scrittura", .enabled(if: ProcessInfo.processInfo.environment["EM_IT"] == "1"))
struct MenuWriteTests {
    @Test("Crea un piatto, lo rilegge, ne cambia il prezzo, lo cancella")
    func roundTrip() async throws {
        let client = SupabaseConfig.makeClient()
        try await signInAdmin(client)          // helper già usato dagli altri test d'integrazione
        let repo = MenuRepository(client: client)
        let categoria = try await repo.categories().first!

        let creato = try await repo.save(MenuItemDraft(
            id: nil, categoryId: categoria.id, name: "Piatto di prova",
            priceCents: 1234, vatRate: 10.0, department: "cucina",
            variants: [], allergens: [.glutine, .latte], sort: 99))
        #expect(creato.priceCents == 1234)
        #expect(creato.allergens.contains(.glutine))
        // L'IVA è in percentuale nel DB (`menu_items.vat_rate numeric`, es. 10.00,
        // non 0.10): FiscalMapping.fiscalDepartment(forVat:) si aspetta la
        // percentuale, quindi si rilegge dal server e non solo dall'eco della save.
        #expect(creato.vatRate == 10.0)
        let riletto = try #require(try await repo.items().first { $0.id == creato.id })
        #expect(riletto.vatRate == 10.0)

        let modificato = try await repo.save(MenuItemDraft(from: creato, priceCents: 1500))
        #expect(modificato.id == creato.id)
        #expect(modificato.priceCents == 1500)
        #expect(modificato.vatRate == 10.0)

        try await repo.delete(itemId: creato.id)
        let rimasti = try await repo.items().filter { $0.id == creato.id }
        #expect(rimasti.isEmpty)
    }

    // Non nel brief, ma nell'interfaccia prodotta: senza un test, saveCategory
    // resterebbe codice mai eseguito contro il DB vero (upsert, RLS, nomi
    // colonna). Si ripulisce da sé: cancella la riga di prova a fine test.
    @Test("Crea e aggiorna una categoria con lo stesso upsert")
    func categoryUpsert() async throws {
        let client = SupabaseConfig.makeClient()
        try await signInAdmin(client)
        let repo = MenuRepository(client: client)
        let id = UUID()

        let creata = try await repo.saveCategory(MenuCategory(id: id, name: "Categoria di prova", sort: 999))
        #expect(creata.id == id)
        #expect(creata.name == "Categoria di prova")

        let aggiornata = try await repo.saveCategory(MenuCategory(id: id, name: "Categoria di prova 2", sort: 999))
        #expect(aggiornata.id == id)
        #expect(aggiornata.name == "Categoria di prova 2")

        _ = try await client.from("menu_categories").delete().eq("id", value: id).execute()
    }

    // Idem: il coperto è dato condiviso (le sale sono seed, non fixture di
    // test), quindi si legge il valore originale e lo si ripristina a fine
    // test invece di cancellare la riga.
    @Test("Il coperto di una sala si aggiorna e si rilegge")
    func coverCharge() async throws {
        let client = SupabaseConfig.makeClient()
        try await signInAdmin(client)
        let menu = MenuRepository(client: client)
        let tables = TableRepository(client: client)
        let sala = try #require(try await tables.rooms().first)
        let originale = sala.coverChargeCents

        try await menu.setCoverCharge(roomId: sala.id, cents: originale + 150)
        let aggiornata = try #require(try await tables.rooms().first { $0.id == sala.id })
        #expect(aggiornata.coverChargeCents == originale + 150)

        try await menu.setCoverCharge(roomId: sala.id, cents: originale)
    }
}
