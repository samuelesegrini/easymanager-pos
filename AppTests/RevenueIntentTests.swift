import Foundation
import Testing
import EMDesignSystem
@testable import EasyManager

/// La formattazione dell'incasso (centesimi → euro) è l'unica logica pura
/// dell'intent; l'aggregazione vive nell'RPC `revenue_today` lato database.
///
/// Le attese sono cambiate con il Piano 11, e **il vecchio formato era
/// sbagliato**: l'intent scriveva `"€ 1234,50"` a mano — simbolo davanti, come
/// in inglese, e senza separatore delle migliaia. In italiano il simbolo sta
/// dopo. Ora la frase passa da `EMMoneyFormat.testo(cents:locale:)`, la stessa regola
/// che scrive i numeri a schermo.
///
/// Le asserzioni non fissano la sequenza esatta di caratteri: fra la cifra e il
/// simbolo Foundation mette uno spazio **unificatore** (U+00A0), non uno
/// normale, e un test che lo scrivesse a mano si romperebbe alla prima
/// differenza di piattaforma senza che nulla sia davvero cambiato. Si prova la
/// regola: la frase porta l'importo formattato dal sistema, con la virgola
/// decimale e il simbolo dove l'italiano lo vuole.
@Suite struct RevenueSummaryTests {
    private let italia = Locale(identifier: "it_IT")

    @Test func theSentenceCarriesTheStandardRendering() {
        for centesimi in [123450, 0, 905] {
            let atteso = EMMoneyFormat.testo(cents: centesimi, locale: italia)
            #expect(revenueSummary(cents: centesimi, locale: italia)
                    == "Incasso di oggi: \(atteso).")
        }
    }

    @Test func italianPutsTheCommaAndTheSymbolLast() {
        let frase = revenueSummary(cents: 123450, locale: italia)
        #expect(frase.contains("1234,50") || frase.contains("1.234,50"))
        // Il simbolo dopo la cifra: è ciò che il vecchio codice sbagliava.
        let importo = EMMoneyFormat.testo(cents: 123450, locale: italia)
        #expect(importo.hasSuffix("€"))
    }

    @Test func padsSingleDigitCents() {
        #expect(EMMoneyFormat.testo(cents: 905, locale: italia).contains("9,05"))
    }

    @Test func zeroWhenNothingClosed() {
        #expect(EMMoneyFormat.testo(cents: 0, locale: italia).contains("0,00"))
    }

    /// La ragione per cui questa frase non si scrive a mano: cambiando lingua
    /// cambia dove va il simbolo, e un intent parlato che lo mette dal lato
    /// sbagliato si sente.
    @Test func theSymbolFollowsTheLanguage() {
        let inglese = EMMoneyFormat.testo(cents: 905, locale: Locale(identifier: "en_US"))
        #expect(inglese.hasPrefix("€"))
        #expect(inglese.contains("9.05"))
    }
}
