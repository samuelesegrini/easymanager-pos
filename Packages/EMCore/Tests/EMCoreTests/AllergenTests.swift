import Testing
import Foundation
@testable import EMCore
@testable import EMCoreDomain

@Suite("Allergen")
struct AllergenTests {
    @Test("Sono esattamente i 14 di legge")
    func fourteen() {
        #expect(Allergen.allCases.count == 14)
    }

    @Test("Il codice sul filo è quello del DB")
    func wireFormat() {
        #expect(Allergen.fruttaAGuscio.rawValue == "frutta_a_guscio")
        #expect(Allergen.solfiti.rawValue == "solfiti")
    }

    @Test("Ogni allergene ha un'etichetta italiana non vuota e diversa dal codice")
    func labels() {
        for a in Allergen.allCases {
            #expect(!a.label.isEmpty)
            #expect(a.label != a.rawValue)
        }
    }

    @Test("Un piatto esaurito ieri è di nuovo disponibile oggi")
    func soldOutExpiresDaily() {
        let ieri = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
        let item = MenuItem.sample(soldOut: true, soldOutAt: ieri)
        #expect(item.isSoldOut == false)
    }

    @Test("Un piatto esaurito poco fa è ancora esaurito")
    func soldOutTodayHolds() {
        let item = MenuItem.sample(soldOut: true, soldOutAt: .now)
        #expect(item.isSoldOut == true)
    }

    @Test("Un piatto non segnato esaurito è disponibile anche senza timbro")
    func notSoldOutIsAvailable() {
        let item = MenuItem.sample(soldOut: false, soldOutAt: nil)
        #expect(item.isSoldOut == false)
    }

    @Test(
        """
        sold_out vero senza timbro resta esaurito: stessa regola di is_sold_out() \
        su Postgres, che tratta sold_out_at null come "esaurito" (non come "libero da giorni")
        """
    )
    func soldOutWithoutStampStillHolds() {
        let item = MenuItem.sample(soldOut: true, soldOutAt: nil)
        #expect(item.isSoldOut == true)
    }
}
