import Testing
import Foundation
import EMCore
import EMCoreDomain
@testable import EasyManager

/// La validazione dell'editor di listini senza montare la view.
@Suite("Editor listini")
struct ListiniViewTests {
    private func listino(name: String = "Pranzo", from: String? = nil, to: String? = nil,
                         weekdays: [Int]? = nil) -> PriceList {
        PriceList(id: UUID(), name: name, channel: nil,
                  activeFrom: from, activeTo: to, weekdays: weekdays, isDefault: false)
    }

    @Test("Un listino senza nome non si salva")
    func rejectsEmptyName() {
        #expect(ListiniModel.validate(listino(name: "   ")) == .nomeMancante)
    }

    @Test("Una fascia oraria a metà non si salva: o entrambe o nessuna")
    func rejectsHalfWindow() {
        #expect(ListiniModel.validate(listino(from: "18:00:00", to: nil)) == .fasciaIncompleta)
        #expect(ListiniModel.validate(listino(from: nil, to: "22:00:00")) == .fasciaIncompleta)
    }

    @Test("Un elenco di giorni vuoto non si salva: vuoto vuol dire mai")
    func rejectsEmptyWeekdays() {
        #expect(ListiniModel.validate(listino(weekdays: [])) == .giorniVuoti)
    }

    @Test("Un giorno fuori dalla settimana non si salva")
    func rejectsOutOfRangeWeekday() {
        // Il vincolo `price_lists_giorni_validi` lo rifiuterebbe comunque: qui si
        // evita solo il viaggio fino al server per sentirsi dire di no.
        #expect(ListiniModel.validate(listino(weekdays: [1, 8])) == .giorniVuoti)
    }

    @Test("Una fascia a cavallo di mezzanotte è valida, non è un errore di battitura")
    func acceptsOvernightWindow() {
        #expect(ListiniModel.validate(listino(from: "22:00:00", to: "02:00:00")) == nil)
    }

    @Test("Un listino completo passa")
    func acceptsComplete() {
        #expect(ListiniModel.validate(listino(from: "12:00:00", to: "15:00:00",
                                             weekdays: [1, 2, 3, 4, 5])) == nil)
    }

    @Test("La descrizione dice a colpo d'occhio quando vale un listino")
    func describesWhenItApplies() {
        #expect(ListiniModel.descrizione(listino(name: "Sempre")) == "sempre")
        #expect(ListiniModel.descrizione(listino(from: "12:00:00", to: "15:00:00"))
                == "12:00-15:00")
        #expect(ListiniModel.descrizione(
            PriceList(id: UUID(), name: "Delivery", channel: .delivery))
                == "delivery")
        #expect(ListiniModel.descrizione(listino(weekdays: [1, 2])) == "lun mar")
    }
}

/// Il flusso dei listini, guidato senza schermata.
///
/// Le regole pure sopra erano già testabili; questo — creare, salvare, cancellare
/// un listino che un ordine sta citando — era chiuso dentro uno `struct View`.
@MainActor
@Suite("Flusso listini")
struct ListiniFlussoTests {
    @Test("Il caricamento prende listini e piatti dallo stesso catalogo")
    func loadTakesBothFromOneCatalog() async {
        let store = MenuDoppio(catalogo: MenuAdminCatalog(
            items: [], priceLists: [PriceList(id: UUID(), name: "Pranzo")]
        ))
        let model = ListiniModel(menu: store)

        await model.carica()

        #expect(model.listini.count == 1)
        #expect(!model.caricamento)
    }

    @Test("Un listino senza nome non arriva al server")
    func anUnnamedListNeverReachesTheServer() async {
        let store = MenuDoppio()
        let model = ListiniModel(menu: store)

        await model.salva(PriceList(id: UUID(), name: "   "))

        #expect(store.listiniSalvati.isEmpty)
        #expect(model.avviso?.contains("nome") == true)
    }

    @Test("Un listino nuovo nasce con un nome, quindi si salva davvero")
    func aNewListIsBornValid() async {
        let store = MenuDoppio()
        let model = ListiniModel(menu: store)

        await model.crea()

        #expect(store.listiniSalvati.count == 1)
        #expect(model.listini.count == 1)
        #expect(model.avviso == nil)
    }

    @Test("Da una postazione che non è admin il salvataggio si ferma e lo dice")
    func aRejectedSaveIsReportedAsAPermission() async {
        let store = MenuDoppio()
        store.scritturaRifiutata = .rejected("42501")
        let model = ListiniModel(menu: store)

        await model.salva(PriceList(id: UUID(), name: "Cena"))

        #expect(model.listini.isEmpty)
        #expect(model.avviso?.contains("admin") == true)
    }

    @Test("Un listino citato da un ordine non si cancella, e l'elenco resta vero")
    func aListInUseIsNotDeletedAndTheListStaysHonest() async {
        let listino = PriceList(id: UUID(), name: "Pranzo")
        let store = MenuDoppio(catalogo: MenuAdminCatalog(priceLists: [listino]))
        store.scritturaRifiutata = .rejected("23503")
        let model = ListiniModel(menu: store)
        await model.carica()

        await model.elimina([listino.id])

        #expect(store.listiniEliminati.isEmpty)
        #expect(model.listini.count == 1)
        #expect(model.avviso?.contains("ordini esistenti") == true)
    }
}

/// I prezzi dentro un listino: cosa significa il campo che si digita.
@MainActor
@Suite("Prezzi di listino")
struct PrezziListinoModelTests {
    @Test("Un campo svuotato toglie l'override e il piatto torna al prezzo di menù")
    func anEmptyFieldRemovesTheOverride() async {
        let piatto = UUID()
        let store = MenuDoppio()
        store.prezziDiListino = [piatto: 900]
        let model = PrezziListinoModel(menu: store, listinoID: UUID())
        await model.carica()
        model.digitato[piatto] = "  "

        await model.conferma(piattoID: piatto)

        #expect(store.prezziTolti == [piatto])
        #expect(model.testo(perPiatto: piatto).isEmpty)
        #expect(model.avviso == nil)
    }

    @Test("Un importo valido si salva, in centesimi")
    func aValidAmountIsSavedInCents() async {
        let piatto = UUID()
        let store = MenuDoppio()
        let model = PrezziListinoModel(menu: store, listinoID: UUID())
        model.digitato[piatto] = "12,50"

        await model.conferma(piattoID: piatto)

        #expect(store.prezziImpostati.count == 1)
        #expect(store.prezziImpostati.first?.1 == 1_250)
        #expect(model.avviso == nil)
    }

    @Test("Un testo che non è un importo non salva niente e lo dice")
    func aNonAmountSavesNothing() async {
        let piatto = UUID()
        let store = MenuDoppio()
        let model = PrezziListinoModel(menu: store, listinoID: UUID())
        model.digitato[piatto] = "dodici euro"

        await model.conferma(piattoID: piatto)

        #expect(store.prezziImpostati.isEmpty)
        #expect(store.prezziTolti.isEmpty)
        #expect(model.avviso?.contains("non è un importo") == true)
    }

    @Test("Un prezzo rifiutato dal server lascia il campo com'era")
    func aRejectedPriceLeavesTheFieldAlone() async {
        let piatto = UUID()
        let store = MenuDoppio()
        store.scritturaRifiutata = .rejected("42501")
        let model = PrezziListinoModel(menu: store, listinoID: UUID())
        model.digitato[piatto] = "9,00"

        await model.conferma(piattoID: piatto)

        #expect(model.testo(perPiatto: piatto) == "9,00")
        #expect(model.avviso?.contains("admin") == true)
    }
}
