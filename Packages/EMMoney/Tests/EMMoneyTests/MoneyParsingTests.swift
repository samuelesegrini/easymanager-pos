import Testing
import Foundation
@testable import EMHardwareKit

/// Leggere un importo digitato a mano è un bordo del sistema: da qui in dentro
/// il denaro è solo centesimi interi.
///
/// I casi che contano non sono quelli che funzionano, sono quelli che devono
/// essere rifiutati: un parser di soldi che accetta troppo sbaglia in silenzio.
@Suite("Money — lettura di un importo digitato")
struct MoneyParsingTests {
    private let italiano = Locale(identifier: "it_IT")
    private let inglese = Locale(identifier: "en_US")

    @Test("Gli importi normali si leggono, con virgola o con punto secondo la lingua")
    func readsPlainAmounts() {
        #expect(Money(euroText: "5", locale: italiano)?.cents == 500)
        #expect(Money(euroText: "5,50", locale: italiano)?.cents == 550)
        #expect(Money(euroText: "0,05", locale: italiano)?.cents == 5)
        #expect(Money(euroText: "12,50", locale: italiano)?.cents == 1250)
        #expect(Money(euroText: "5.50", locale: inglese)?.cents == 550)
    }

    @Test("Il separatore delle migliaia si rifiuta, non si legge mille volte meno")
    func rejectsThousandsSeparator() {
        // Il vecchio parser scritto a mano leggeva "1.234,56" come 1,23 € e lo
        // accettava in silenzio. Rifiutarlo è la seconda uscita accettabile:
        // l'utente riscrive senza punto e nessuno incassa mille volte meno.
        #expect(Money(euroText: "1.234,56", locale: italiano) == nil)
        #expect(Money(euroText: "1,234.56", locale: inglese) == nil)
        // Senza separatore un importo sotto il tetto entra senza storie.
        // (`1234,56` resterebbe fuori comunque: supera i 1.000 € per unità.)
        #expect(Money(euroText: "234,56", locale: italiano)?.cents == 23_456)
    }

    @Test("Il terzo decimale si arrotonda al centesimo")
    func roundsToCent() {
        #expect(Money(euroText: "5,555", locale: italiano)?.cents == 556)
        #expect(Money(euroText: "5,554", locale: italiano)?.cents == 555)
    }

    @Test("Un separatore da solo non è un importo, tantomeno gratis")
    func rejectsLoneSeparators() {
        // Il vecchio parser rispondeva 0: il piatto diventava un regalo.
        #expect(Money(euroText: ".", locale: italiano) == nil)
        #expect(Money(euroText: ",", locale: italiano) == nil)
        #expect(Money(euroText: "", locale: italiano) == nil)
        #expect(Money(euroText: "   ", locale: italiano) == nil)
    }

    @Test("Il testo che non è un numero viene rifiutato, anche se comincia bene")
    func rejectsGarbage() {
        #expect(Money(euroText: "5abc", locale: italiano) == nil)
        #expect(Money(euroText: "5 €", locale: italiano) == nil)
        #expect(Money(euroText: "1,2,3", locale: italiano) == nil)
        #expect(Money(euroText: "0x10", locale: italiano) == nil)
        #expect(Money(euroText: "1e3", locale: italiano) == nil)
    }

    @Test("Gli importi negativi non si digitano: per togliere c'è lo storno")
    func rejectsNegative() {
        #expect(Money(euroText: "-1", locale: italiano) == nil)
        #expect(Money(euroText: "-0,01", locale: italiano) == nil)
    }

    @Test("Sopra il tetto si rifiuta invece di far esplodere il server")
    func rejectsAboveCeiling() {
        // `order_lines.price_override_cents` è un int4: senza tetto, un importo
        // enorme parte e il server risponde 22003 con il tavolo già incastrato.
        #expect(Money(euroText: "1000", locale: italiano)?.cents == 100_000)
        #expect(Money(euroText: "1000,01", locale: italiano) == nil)
        #expect(Money(euroText: "99999999999", locale: italiano) == nil)
        #expect(Money(euroText: String(repeating: "9", count: 39), locale: italiano) == nil)
    }

    @Test("Il giro completo torna al punto di partenza")
    func roundTrip() {
        for cents in [0, 5, 550, 1250, 100_000] {
            let testo = Money(cents: cents).formatted()
            #expect(Money(euroText: testo, locale: italiano)?.cents == cents)
        }
    }
}
