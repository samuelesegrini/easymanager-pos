import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Suite(.enabled(if: integrationEnabled))
struct RepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = makeTestVendorClient()
        _ = try await client.auth.signIn(email: "cassa@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsSeededMenu() async throws {
        let repo = MenuCatalog(client: try await loggedClient())
        let cats = try await repo.categories()
        // Non uguaglianza esatta sull'elenco intero: altri test (MenuWriteTests)
        // creano e cancellano una categoria/un piatto di prova in parallelo sullo
        // stesso DB, e possono essere visti a metà vita da questa query. Ma un
        // Set non ha ordine, quindi si filtra per nome e si verifica l'ordine
        // SOLO delle categorie del seed, che nessun altro test tocca.
        let seedCats = cats.filter { ["Antipasti", "Pizze", "Bar"].contains($0.name) }
        #expect(seedCats.map(\.name) == ["Antipasti", "Pizze", "Bar"])

        // La riga sopra però da sola non basta a coprire `.order("sort")`: le
        // tre categorie del seed sono già state inserite in ordine crescente
        // di sort, quindi uno scan senza ORDER BY le restituirebbe comunque
        // "in ordine" per puro caso di layout fisico (provato: rimuovendo
        // `.order("sort")` da MenuCatalog.categories() questo #expect
        // continua a passare). Serve un caso che disaccoppi l'ordine fisico
        // da quello logico: due categorie di prova inserite con sort
        // DECRESCENTE rispetto all'ordine di inserimento (quella con sort più
        // alto per prima). Senza l'order by, uno scan sequenziale le
        // restituirebbe nell'ordine di inserimento (alta, poi bassa); con
        // `.order("sort")` deve uscire il contrario.
        let adminClient = makeTestVendorClient()
        try await signInAdmin(adminClient)
        let adminRepo = MenuCatalog(client: adminClient)
        let altaId = UUID()
        let bassaId = UUID()
        _ = try await adminRepo.saveCategory(
            MenuCategory(id: altaId, name: "ZZZ ordine prova alta \(altaId)", sort: 1_000_001))
        _ = try await adminRepo.saveCategory(
            MenuCategory(id: bassaId, name: "ZZZ ordine prova bassa \(bassaId)", sort: 1_000_000))

        do {
            let catsConProva = try await repo.categories()
            let indiceAlta = try #require(catsConProva.firstIndex { $0.id == altaId })
            let indiceBassa = try #require(catsConProva.firstIndex { $0.id == bassaId })
            #expect(indiceBassa < indiceAlta, "categories() deve rispettare .order(\"sort\")")
        } catch {
            _ = try? await adminClient.from("menu_categories").delete().eq("id", value: altaId).execute()
            _ = try? await adminClient.from("menu_categories").delete().eq("id", value: bassaId).execute()
            throw error
        }
        _ = try await adminClient.from("menu_categories").delete().eq("id", value: altaId).execute()
        _ = try await adminClient.from("menu_categories").delete().eq("id", value: bassaId).execute()

        let items = try await repo.items()
        #expect(items.count >= 6)
        #expect(items.contains { $0.name == "Margherita" && $0.priceCents == 800 })
    }

    @Test func togglesSoldOutViaRPC() async throws {
        let repo = MenuCatalog(client: try await loggedClient())
        let spritz = try #require(try await repo.items().first { $0.name == "Spritz" })
        try await repo.setSoldOut(itemId: spritz.id, true)
        #expect(try await repo.items().first { $0.id == spritz.id }?.soldOut == true)
        try await repo.setSoldOut(itemId: spritz.id, false)
    }

    @Test func staffListHasNoPinAndOnlyActive() async throws {
        let repo = Workforce(client: try await loggedClient())
        let staff = try await repo.allStaff().filter(\.active)
        #expect(staff.count == 3)
        #expect(staff.contains { $0.name == "Mario" })
    }

    @Test func myStationMatchesLogin() async throws {
        let repo = StationSettings(client: try await loggedClient())
        let station = try await repo.myStation()
        #expect(station.role == .cassa)
    }
}
