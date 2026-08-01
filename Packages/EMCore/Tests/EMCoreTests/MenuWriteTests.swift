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
            priceCents: 1234, vatRate: 0.10, department: "cucina",
            variants: [], allergens: [.glutine, .latte], sort: 99))
        #expect(creato.priceCents == 1234)
        #expect(creato.allergens.contains(.glutine))

        let modificato = try await repo.save(MenuItemDraft(from: creato, priceCents: 1500))
        #expect(modificato.id == creato.id)
        #expect(modificato.priceCents == 1500)

        try await repo.delete(itemId: creato.id)
        let rimasti = try await repo.items().filter { $0.id == creato.id }
        #expect(rimasti.isEmpty)
    }
}
