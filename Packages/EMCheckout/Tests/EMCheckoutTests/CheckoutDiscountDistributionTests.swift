import Testing
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

@Suite("Ripartizione dello sconto")
struct CheckoutDiscountDistributionTests {
    /// La proprietà che il resto del sistema dà per scontata: la somma torna.
    ///
    /// Se non tornasse, `buildBalancedFiscalReceipt` rifiuterebbe il documento e
    /// l'emissione fallirebbe a conto già incassato.
    @Test("La somma delle quote fa esattamente lo sconto")
    func quotasSumToTheDiscountExactly() {
        let casi: [(sconto: Int, pesi: [Int])] = [
            (400, [3000, 1000]),
            (1, [1, 1, 1]),
            (100, [333, 333, 334]),
            (7, [1, 2, 3]),
            (999, [1000]),
            (250, [700, 700, 700]),
            (33, [10, 10, 10, 10, 10]),
        ]

        for caso in casi {
            let quote = distributeDiscount(
                Money(cents: caso.sconto),
                over: caso.pesi.map { Money(cents: $0) }
            )
            let somma = quote.reduce(0) { $0 + $1.cents }
            // Non lo sconto chiesto: lo sconto **applicato**. Oltre il totale del
            // conto lo sconto vale il totale, e la somma deve tornare a quello.
            let atteso = min(caso.sconto, caso.pesi.reduce(0, +))
            #expect(somma == atteso, "sconto \(caso.sconto) su pesi \(caso.pesi) ha dato \(somma), atteso \(atteso)")
        }
    }

    @Test("Ogni quota resta proporzionale al proprio peso")
    func quotasFollowTheWeights() {
        // 40,00 € di cucina e 10,00 € di bibite: uno sconto di 5,00 € toglie
        // 4,00 € alla base al 10% e 1,00 € a quella al 22%.
        let quote = distributeDiscount(Money(cents: 500), over: [Money(cents: 4000), Money(cents: 1000)])
        #expect(quote == [Money(cents: 400), Money(cents: 100)])
    }

    @Test("Nessuna quota supera la propria base")
    func noQuotaExceedsItsWeight() {
        // Sconto pari al totale: ogni base va a zero, nessuna sotto.
        let pesi = [Money(cents: 1), Money(cents: 2), Money(cents: 997)]
        let quote = distributeDiscount(Money(cents: 1000), over: pesi)
        #expect(quote == pesi)
        for (quota, peso) in zip(quote, pesi) {
            #expect(quota <= peso)
        }
    }

    @Test("Uno sconto oltre il totale vale il totale, non di più")
    func discountIsCappedAtTheBillTotal() {
        let quote = distributeDiscount(Money(cents: 999_999), over: [Money(cents: 800), Money(cents: 200)])
        #expect(quote.reduce(0) { $0 + $1.cents } == 1000)
    }

    @Test("Le basi a zero non ricevono sconto")
    func zeroWeightsGetNothing() {
        let quote = distributeDiscount(Money(cents: 100), over: [Money(cents: 0), Money(cents: 500), Money(cents: 0)])
        #expect(quote[0] == .zero)
        #expect(quote[2] == .zero)
        #expect(quote[1] == Money(cents: 100))
    }

    @Test("Sconto nullo, pesi nulli e liste vuote non rompono nulla")
    func degenerateInputsAreSafe() {
        #expect(distributeDiscount(Money(cents: 100), over: []) == [])
        #expect(distributeDiscount(.zero, over: [Money(cents: 100)]) == [.zero])
        #expect(distributeDiscount(Money(cents: 100), over: [.zero, .zero]) == [.zero, .zero])
    }

    /// I fattori arrivano entrambi dal conto e il prodotto sfonda i 64 bit molto
    /// prima del limite di `Money`. Il calcolo passa da `multipliedFullWidth`
    /// proprio per non far cadere la cassa su un importo assurdo.
    @Test("Importi enormi non fanno overflow")
    func hugeAmountsDoNotOverflow() {
        let grande = Money(cents: Int.max / 4)
        let quote = distributeDiscount(grande, over: [grande, grande])
        #expect(quote.reduce(0) { $0 + $1.cents } == grande.cents)
    }

    /// A parità di frazione il centesimo va a chi viene prima: senza una regola
    /// esplicita il risultato dipenderebbe dall'ordine di iterazione e i test
    /// diventerebbero intermittenti.
    @Test("Il resto è deterministico a parità di frazione")
    func remainderAssignmentIsDeterministic() {
        for _ in 0..<20 {
            let quote = distributeDiscount(Money(cents: 100), over: Array(repeating: Money(cents: 300), count: 3))
            #expect(quote == [Money(cents: 34), Money(cents: 33), Money(cents: 33)])
        }
    }
}
