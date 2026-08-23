import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

/// Il food cost dice quanto **sa**, non una percentuale su dati parziali.
///
/// Il difetto che questo previene non è di calcolo: è che una percentuale
/// arrotondata su metà ingredienti sembra un food cost, e sui food cost si
/// decide se togliere un piatto dal menù.
@Suite struct DishCostTests {
    private func costo(ingredienti: Int, conPrezzo: Int,
                       costoCents: Int?, priceCents: Int = 1000) -> DishCost {
        try! EMJSON.decoder.decode(DishCost.self, from: Data("""
        {"menu_item_id":"3fef3958-8d71-4712-ba2b-432c399a4966","name":"Tagliere",
         "price_cents":\(priceCents),"ingredienti":\(ingredienti),
         "ingredienti_con_prezzo":\(conPrezzo),
         "costo_cents":\(costoCents.map(String.init) ?? "null")}
        """.utf8))
    }

    @Test func conTuttiIPrezziLIncidenzaSiCalcola() {
        let c = costo(ingredienti: 3, conPrezzo: 3, costoCents: 300, priceCents: 1000)
        #expect(c.completo)
        #expect(c.incidenzaPercentuale == 30)
    }

    /// Il caso che conta: manca un prezzo e la percentuale **non esce**.
    /// Sarebbe stata 30%, e sarebbe stata una bugia.
    @Test func senzaUnPrezzoNonCEIncidenza() {
        let c = costo(ingredienti: 3, conPrezzo: 2, costoCents: 300)
        #expect(!c.completo)
        #expect(c.incidenzaPercentuale == nil)
    }

    /// Il costo resta e si mostra: è un **minimo**, ed è comunque
    /// un'informazione. È l'incidenza a non potersi calcolare.
    @Test func ilCostoParzialeSiVedeLoStesso() {
        let c = costo(ingredienti: 3, conPrezzo: 2, costoCents: 300)
        #expect(c.costoCents == 300)
    }

    @Test func nessunIngredienteConPrezzoNonEUnPiattoCompleto() {
        let c = costo(ingredienti: 2, conPrezzo: 0, costoCents: nil)
        #expect(!c.completo)
        #expect(c.incidenzaPercentuale == nil)
    }

    /// Un piatto a prezzo zero (omaggio, incluso in un menù) non ha
    /// un'incidenza: dividere per zero darebbe infinito, che a schermo sarebbe
    /// peggio di niente.
    @Test func unPiattoGratisNonHaIncidenza() {
        let c = costo(ingredienti: 1, conPrezzo: 1, costoCents: 300, priceCents: 0)
        #expect(c.incidenzaPercentuale == nil)
    }
}
