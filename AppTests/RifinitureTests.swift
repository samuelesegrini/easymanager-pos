import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Piano 17 lato app: mappatura dei piatti dei portali, riprova e capienza.
@Suite("Rifiniture 0.3")
struct RifinitureTests {
    private actor Registro {
        private(set) var chiamate: [String] = []
        func scrivi(_ c: String) { chiamate.append(c) }
    }

    private struct DiarioDoppio: IntegrationLogData {
        let registro: Registro
        let eventi: [IntegrationEvent]
        let daMappare: [ExternalItemToMap]
        var esito = RetryOutcome(ok: true, id: UUID(), error: nil)

        func recent(limit: Int) async throws(AdminDataFailure) -> [IntegrationEvent] { eventi }
        func itemsToMap() async throws(AdminDataFailure) -> [ExternalItemToMap] { daMappare }
        func map(_ item: ExternalItemToMap, to menuItemID: UUID) async throws(AdminDataFailure) {
            await registro.scrivi("map:\(item.externalRef)")
        }
        func retry(eventID: UUID) async throws(AdminDataFailure) -> RetryOutcome {
            await registro.scrivi("retry:\(eventID)")
            return esito
        }
    }

    private static func evento(_ errore: String?, source: String = "deliverect") -> IntegrationEvent {
        IntegrationEvent(id: UUID(), source: source, externalId: "EXT-\(Int.random(in: 1...999))",
                         kind: "order.created", receivedAt: Date(), processedAt: nil, error: errore)
    }

    @Test("Mappare un piatto riprova solo gli ordini che lo aspettavano")
    @MainActor
    func mappaERiprova() async throws {
        let registro = Registro()
        let aspetta = Self.evento("piatto esterno non mappato: SKU-9")
        let altro = Self.evento("piatto esterno non mappato: SKU-7")
        let altroPortale = Self.evento("piatto esterno non mappato: SKU-9", source: "glovo")
        let codice = ExternalItemToMap(source: "deliverect", externalRef: "SKU-9",
                                       externalName: "Pizza del giorno", eventi: 1, ultimo: Date())
        let model = IntegrazioniModel(
            data: DiarioDoppio(registro: registro, eventi: [aspetta, altro, altroPortale], daMappare: [codice]),
            menu: PreviewMenuAdminData())
        await model.carica()
        #expect(model.daMappare == [codice])
        let piatto = try #require(model.piatti.first)

        await model.mappa(codice, a: piatto)

        #expect(await registro.chiamate == ["map:SKU-9", "retry:\(aspetta.id)"])
        #expect(model.avviso?.contains("1 ordini sono entrati") == true)
    }

    @Test("Una riprova che non entra dice perché")
    @MainActor
    func riprovaFallita() async {
        let registro = Registro()
        let fallito = Self.evento("evento senza richiesta registrata: va reinviato dal portale")
        var diario = DiarioDoppio(registro: registro, eventi: [fallito], daMappare: [])
        diario.esito = RetryOutcome(ok: false, id: nil, error: "va reinviato dal portale")
        let model = IntegrazioniModel(data: diario, menu: PreviewMenuAdminData())

        let entrato = await model.riprova(fallito)

        #expect(!entrato)
        #expect(model.avviso?.contains("va reinviato dal portale") == true)
        #expect(model.inRiprova.isEmpty)
    }

    @Test("La capienza si legge, si toglie e si salva")
    @MainActor
    func capienza() async {
        let data = PreviewReservationCapacityData(maxCovers: 60)
        let model = CapienzaModel(data: data)
        await model.carica()
        #expect(model.limitata)
        #expect(model.coperti == 60)

        model.limitata = false
        await model.salva()
        #expect(model.salvata)
        #expect(try! await data.capacity() == nil)

        let vuota = CapienzaModel(data: PreviewReservationCapacityData(maxCovers: nil))
        await vuota.carica()
        #expect(!vuota.limitata)
        vuota.limitata = true
        vuota.coperti = 0
        #expect(!vuota.valida)
    }

    @Test("Senza server la capienza lo dice")
    @MainActor
    func capienzaNonRaggiungibile() async {
        let model = CapienzaModel(data: PreviewReservationCapacityData(failure: .unavailable("unavailable")))
        await model.carica()
        #expect(model.avviso != nil)
    }
}
