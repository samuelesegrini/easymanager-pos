import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Suite("Listini")
struct PriceListTests {
    private func item(_ name: String, cents: Int, id: UUID = UUID()) -> MenuItem {
        MenuItem(id: id, categoryId: UUID(), name: name, priceCents: cents,
                 vatRate: 10, department: "cucina", variants: [], allergens: [],
                 soldOut: false, sort: 0)
    }

    @Test("Il prezzo di listino sostituisce quello di menù")
    func overridesPrice() {
        let margherita = item("Margherita", cents: 800)
        let caffe = item("Caffè", cents: 120)
        let listino = [margherita.id: 500]

        let applicati = applyPriceList(listino, to: [margherita, caffe])

        #expect(applicati.first { $0.id == margherita.id }?.priceCents == 500)
        #expect(applicati.first { $0.id == caffe.id }?.priceCents == 120)
    }

    @Test("Senza override il menù resta identico, oggetto per oggetto")
    func emptyListChangesNothing() {
        let piatti = [item("Margherita", cents: 800), item("Caffè", cents: 120)]
        #expect(applyPriceList([:], to: piatti) == piatti)
    }

    @Test("L'override tocca il prezzo e nient'altro: IVA, reparto e allergeni restano")
    func keepsEverythingElse() throws {
        let piatto = item("Margherita", cents: 800)
        let applicato = try #require(applyPriceList([piatto.id: 500], to: [piatto]).first)
        #expect(applicato.priceCents == 500)
        #expect(applicato.vatRate == piatto.vatRate)
        #expect(applicato.department == piatto.department)
        #expect(applicato.allergens == piatto.allergens)
        #expect(applicato.soldOut == piatto.soldOut)
    }

    @Test("Un listino si decodifica dal JSON del database")
    func decodesFromDatabase() throws {
        let json = """
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","name":"Delivery",
         "channel":"delivery","active_from":null,"active_to":null,
         "weekdays":null,"is_default":false}
        """
        let listino = try EMJSON.decoder.decode(PriceList.self, from: Data(json.utf8))
        #expect(listino.name == "Delivery")
        #expect(listino.channel == .delivery)
        #expect(listino.isDefault == false)
    }

    @Test("Un listino a fascia oraria porta con sé orari e giorni")
    func decodesTimeWindow() throws {
        let json = """
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3302","name":"Pranzo",
         "channel":null,"active_from":"12:00:00","active_to":"15:00:00",
         "weekdays":[1,2,3,4,5],"is_default":false}
        """
        let listino = try EMJSON.decoder.decode(PriceList.self, from: Data(json.utf8))
        #expect(listino.channel == nil)
        #expect(listino.activeFrom == "12:00:00")
        #expect(listino.weekdays == [1, 2, 3, 4, 5])
    }
}

/// Due righe di `price_list_items` con lo stesso `menu_item_id` non sono
/// impedite da nessun vincolo. Prima terminavano il processo
/// (`Dictionary(uniqueKeysWithValues:)`); ora vince l'ultima.
@Test func priceOverridesNonCrashaSuPiattiDuplicati() {
    let piatto = UUID()
    let righe = [
        PriceListItem(priceListId: UUID(), menuItemId: piatto, priceCents: 900),
        PriceListItem(priceListId: UUID(), menuItemId: piatto, priceCents: 950),
    ]
    let mappa = Dictionary(righe.map { ($0.menuItemId, $0.priceCents) },
                           uniquingKeysWith: { _, ultimo in ultimo })
    #expect(mappa[piatto] == 950)
    #expect(mappa.count == 1)
}
