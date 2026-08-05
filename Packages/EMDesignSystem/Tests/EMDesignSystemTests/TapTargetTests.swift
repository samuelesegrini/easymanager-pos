import Testing
import SwiftUI
@testable import EMDesignSystem

struct TapTargetTests {
    /// 44 pt è il minimo delle Human Interface Guidelines: nessuna scala può
    /// stare sotto, o il modifier legittimerebbe un bersaglio troppo piccolo.
    @Test func noScaleIsSmallerThanTheSystemMinimum() {
        for scala in EMTapTarget.allCases {
            #expect(scala.base >= 44)
        }
    }

    @Test func scalesAreOrderedAndDistinct() {
        #expect(EMTapTarget.compatto.base < EMTapTarget.riga.base)
        #expect(EMTapTarget.riga.base < EMTapTarget.primario.base)
    }

    /// La riga operativa è quella del servizio: KDS, comanda, piastrelle. È il
    /// controllo più toccato del locale e sta a 56, non al minimo di sistema.
    @Test func theOperationalRowKeepsItsHistoricalHeight() {
        #expect(EMTapTarget.riga.base == 56)
    }

    /// L'alias di compatibilità deve valere quello che valeva prima, non un
    /// numero nuovo: `OrderTakingView` lo usa ancora per i `+`/`−` della
    /// quantità, e se qui passasse a `primario` quei tasti crescerebbero da 56 a
    /// 72 senza che nessuno l'abbia chiesto e senza che niente lo dica.
    @Test func theCompatibilityAliasStillMeansWhatItAlwaysMeant() {
        #expect(EMTheme.tapTargetMinHeight == 56)
        #expect(EMTheme.tapTargetMinHeight == EMTapTarget.riga.base)
    }
}
