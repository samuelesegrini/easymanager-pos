import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// La 1.1: lista d'attesa, durate, foglio del servizio ed elenco allergeni.
@Suite("Servizio più veloce")
@MainActor
struct ServizioTests {
    private let ora = Date(timeIntervalSince1970: 1_800_000_000)

    private func gruppo(
        _ coperti: Int = 2, tavolo: String? = "3", fra minuti: Double = 0,
        libero: Bool = false, daPulire: Bool = false
    ) -> WaitlistEntry {
        WaitlistEntry(id: UUID(), name: "Bianchi", covers: coperti, createdAt: ora,
                      tableId: tavolo.map { _ in UUID() }, tableName: tavolo,
                      freeAt: ora.addingTimeInterval(minuti * 60), tableFree: libero, needsCleaning: daPulire)
    }

    private func lista(_ data: PreviewServizioData) -> ListaAttesaModel {
        ListaAttesaModel(data: data, floor: PreviewFloorAdminData(), staffID: nil)
    }

    // MARK: Lista d'attesa

    @Test("Ripetere dopo un errore rimanda la stessa richiesta, la prossima è nuova")
    func riprovaSenzaDoppioni() async throws {
        let data = PreviewServizioData(gruppi: [])
        let model = lista(data)
        model.nome = "Rossi"
        data.fallisci(con: .mutationMayHaveCommitted(nil))
        await model.aggiungi()
        #expect(model.avviso != nil)
        #expect(model.nome == "Rossi")

        data.fallisci(con: nil)
        await model.aggiungi()
        #expect(model.avviso == nil && model.nome.isEmpty)
        model.nome = "Neri"
        await model.aggiungi()

        let chiamate = data.chiamate
        try #require(chiamate.count == 3)
        #expect(chiamate[0] == chiamate[1])
        #expect(chiamate[1] != chiamate[2])
        #expect(model.gruppi.map(\.name) == ["Rossi", "Neri"])
    }

    @Test("Senza un nome non si mette in lista nessuno")
    func nomeObbligatorio() async {
        let data = PreviewServizioData(gruppi: [])
        let model = lista(data)
        model.nome = "  "
        await model.aggiungi()
        #expect(data.chiamate.isEmpty)
    }

    @Test("Un tavolo preso da altri si spiega, e il gruppo resta in lista")
    func tavoloPreso() async {
        let atteso = gruppo(libero: true)
        let data = PreviewServizioData(gruppi: [atteso])
        let model = lista(data)
        await model.carica()
        data.fallisci(con: .backend("EMOCC"))

        #expect(await model.accomoda(atteso, tavolo: UUID(), nome: "3") == nil)
        #expect(model.avviso?.contains("appena preso") == true)
        #expect(model.gruppi == [atteso])
    }

    @Test("Chi si siede porta con sé il conto e i suoi coperti")
    func siSiede() async throws {
        let atteso = gruppo(5, libero: true)
        let model = lista(PreviewServizioData(gruppi: [atteso]))
        await model.carica()
        let servito = try #require(await model.accomoda(atteso, tavolo: UUID(), nome: "3"))
        #expect(servito.covers == 5 && servito.orderId != nil)
        #expect(model.gruppi.isEmpty)
    }

    @Test("La proposta si legge senza fare conti")
    func proposte() {
        func testo(_ gruppo: WaitlistEntry) -> String { ListaAttesaModel.proposta(gruppo, ora: ora) }
        #expect(testo(gruppo(libero: true)) == "Tavolo 3 libero")
        #expect(testo(gruppo(libero: true, daPulire: true)) == "Tavolo 3, da pulire")
        #expect(testo(gruppo(fra: 10)) == "Tavolo 3 fra poco")
        #expect(testo(gruppo(fra: 22)) == "Tavolo 3 fra circa 25 min")
        #expect(testo(gruppo(tavolo: nil)) == "Per ora nessun tavolo adatto")
    }

    // MARK: Durate

    @Test("Si scrivono solo le fasce toccate, e spegnerne una torna alla misura")
    func durateToccate() async {
        let data = PreviewServizioData()
        let model = DurateModel(data: data)
        await model.carica()
        #expect(model.fasce.map(\.daCoperti) == [1, 3, 5, 7])
        model.fasce[0].aMano = true
        model.fasce[0].minuti = 90
        model.fasce[2].aMano = false
        await model.salva()
        #expect(data.chiamate == ["durata:1:90", "durata:5:misurata"])
        #expect(model.finito)
    }

    @Test("Con pochi conti la fascia dice perché resta su due ore")
    func pocheMisure() async {
        let model = DurateModel(data: PreviewServizioData())
        await model.carica()
        #expect(model.misura(model.fasce[0]).contains("143"))
        #expect(model.misura(model.fasce[3]).hasPrefix("Due ore"))
    }

    // MARK: Foglio del servizio

    @Test("Mezzanotte e mezza appartiene alla sera prima")
    func giornataLunga() throws {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let sera = try #require(calendario.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20)))
        let notte = try #require(calendario.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0, minute: 30)))
        let giornata = FoglioServizio.giornata(di: sera, calendario: calendario)
        #expect(FoglioServizio.giornata(di: notte, calendario: calendario) == giornata)
        #expect(giornata.da <= sera && notte < giornata.a)
        #expect(calendario.component(.hour, from: giornata.da) == 4)
    }

    @Test("Il foglio dice allergie, abituali e tavoli da sistemare, e non esegue quello che la gente scrive")
    func foglio() {
        let foglio = FoglioServizio(arrivi: [
            ServiceSheetRow(reservationId: UUID(), startsAt: ora, customerName: "Ada <b>& C.", covers: 3,
                            tableName: "3", seats: 2, tags: ["abituale"], allergies: "noci", visits: 4),
            ServiceSheetRow(reservationId: UUID(), startsAt: ora, customerName: "Rossi", covers: 6),
        ])
        #expect(foglio.coperti == 9 && foglio.senzaTavolo == 1 && foglio.conAllergie.count == 1)
        let html = Fogli.servizio(foglio, giorno: ora, locale: "Da Ada")
        #expect(html.contains("Ada &lt;b&gt;&amp; C."))
        #expect(html.contains("ALLERGIE: noci"))
        #expect(html.contains("gennaio 2027"))
        #expect(html.contains("abituale, già venuto 4 volte"))
        #expect(html.contains("3 (ha 2 posti)"))
        #expect(html.contains("da assegnare"))
    }

    // MARK: Allergeni

    @Test("L'elenco ha tutti i piatti, e avvisa su quelli senza indicazioni")
    func allergeni() {
        let elenco = ElencoAllergeni(categorie: MenuCategory.previewList, piatti: MenuItem.previewList, locale: "")
        let html = Fogli.allergeni(categorie: elenco.categorie, piatti: elenco.piatti, locale: "", data: ora)
        for piatto in elenco.piatti { #expect(html.contains(Fogli.testo(piatto.name))) }
        #expect(!elenco.senzaIndicazioni.isEmpty)
        #expect(html.contains("nessuno indicato"))
        #expect(elenco.avviso.contains(elenco.senzaIndicazioni[0].name))
    }
}
