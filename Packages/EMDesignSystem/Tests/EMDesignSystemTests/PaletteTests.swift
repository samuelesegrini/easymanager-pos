import Testing
import SwiftUI
@testable import EMDesignSystem

/// La matematica su cui poggia ogni garanzia di questo pacchetto.
///
/// Se sbaglia qui, i test della tavolozza passano misurando la cosa sbagliata:
/// per questo i valori attesi sono le costanti note della specifica WCAG e non
/// numeri ricavati dal nostro stesso codice.
struct ColorMathTests {
    @Test func whiteOnBlackIsTheCanonicalMaximum() {
        let bianco = EMColorToken.RGB(red: 1, green: 1, blue: 1)
        let nero = EMColorToken.RGB(red: 0, green: 0, blue: 0)
        #expect(abs(bianco.relativeLuminance - 1.0) < 0.0001)
        #expect(abs(nero.relativeLuminance - 0.0) < 0.0001)
        #expect(abs(bianco.contrastRatio(to: nero) - 21.0) < 0.01)
    }

    @Test func contrastIsSymmetric() {
        let a = EMColorToken.RGB(red: 0.2, green: 0.6, blue: 0.9)
        let b = EMColorToken.RGB(red: 0.95, green: 0.95, blue: 0.9)
        #expect(abs(a.contrastRatio(to: b) - b.contrastRatio(to: a)) < 0.0001)
    }

    @Test func aColorHasNoDistanceFromItself() {
        let c = EMColorToken.RGB(red: 0.4, green: 0.1, blue: 0.7)
        #expect(c.deltaE(to: c) < 0.0001)
    }

    // Il grigio non ha tinta: e' l'unico controllo che distingue una cromaticita'
    // vera da un numero qualsiasi, ed e' la ragione per cui `neutro` e' esente
    // dal pavimento di cromaticita' della tavolozza.
    @Test func greyHasNoChroma() {
        #expect(EMColorToken.RGB(red: 0.5, green: 0.5, blue: 0.5).chroma < 1.0)
        #expect(EMColorToken.RGB(red: 1, green: 0, blue: 0).chroma > 50.0)
    }
}

/// Le garanzie della tavolozza, provate sui valori memorizzati.
///
/// Un pavimento di contrasto è una regola di accessibilità; un pavimento di
/// cromaticità è ciò che impedisce di «risolvere» un contrasto scarso spingendo
/// il colore verso il nero, dove smette di leggersi come una tinta e diventa
/// soltanto scuro.
struct PaletteTests {
    /// Le quattro varianti nell'ordine di ``EMColorToken/tutteLeVarianti``.
    private let nomi = ["chiaro", "scuro", "chiaro AC", "scuro AC"]
    /// Accento sopra la superficie: 3:1 (elemento non testuale), 4,5:1 in alto contrasto.
    private let pavimentoAccento = [3.0, 3.0, 4.5, 4.5]
    /// Testo dentro il riempimento tinto: 4,5:1, 7:1 in alto contrasto.
    private let pavimentoFondo = [4.5, 4.5, 7.0, 7.0]

    @Test func everyAccentReadsAgainstItsSurface() {
        for ruolo in EMStatusRole.allCases {
            let accento = EMPalette.accento(ruolo).tutteLeVarianti
            let superficie = EMPalette.superficie.tutteLeVarianti
            for i in 0..<4 {
                let r = accento[i].contrastRatio(to: superficie[i])
                #expect(r >= pavimentoAccento[i],
                        "\(ruolo) \(nomi[i]): \(r) sotto \(pavimentoAccento[i])")
            }
        }
    }

    /// La terza coppia, quella che nessuno dei due test sopra misura.
    ///
    /// `EMStatusBadge` non disegna il bordo e il simbolo sopra `superficie`: li
    /// disegna sopra il proprio riempimento tinto, `EMPalette.fondo(ruolo)` —
    /// guarda `forma.stroke(...)` e l'`Image` in `EMStatusBadge.body`. `EMNotice`
    /// fa lo stesso con l'icona e il bordo del riquadro. `everyAccentReadsAgainstItsSurface`
    /// prova accento-su-superficie, `textStaysReadableInsideEveryTintedFill` prova
    /// testo-su-fondo: nessuno dei due prova accento-su-fondo, che è la coppia che
    /// finisce davvero sotto gli occhi in un badge o in un avviso. Stessi pavimenti
    /// dell'accento sulla superficie: è lo stesso genere di elemento non testuale,
    /// cambia solo cosa gli sta sotto.
    @Test func everyAccentReadsAgainstItsTintedFillToo() {
        for ruolo in EMStatusRole.allCases {
            let accento = EMPalette.accento(ruolo).tutteLeVarianti
            let fondo = EMPalette.fondo(ruolo).tutteLeVarianti
            for i in 0..<4 {
                let r = accento[i].contrastRatio(to: fondo[i])
                #expect(r >= pavimentoAccento[i],
                        "\(ruolo) \(nomi[i]): \(r) sotto \(pavimentoAccento[i])")
            }
        }
    }

    @Test func textStaysReadableInsideEveryTintedFill() {
        for ruolo in EMStatusRole.allCases {
            let fondo = EMPalette.fondo(ruolo).tutteLeVarianti
            let testo = EMPalette.suFondo.tutteLeVarianti
            for i in 0..<4 {
                let r = fondo[i].contrastRatio(to: testo[i])
                #expect(r >= pavimentoFondo[i],
                        "\(ruolo) \(nomi[i]): \(r) sotto \(pavimentoFondo[i])")
            }
        }
    }

    /// L'invariante che chiude E1 per sempre: due ruoli non si somigliano mai.
    ///
    /// Va misurata in CIELAB e non in contrasto WCAG. Il contrasto è luminanza, e
    /// direbbe che `urgenza` e `richiamo` sono identici solo perché rosso e
    /// magenta hanno la stessa chiarezza — che è esattamente il tipo di errore
    /// che questo test esiste per impedire.
    @Test func noTwoRolesLookAlike() {
        let ruoli = EMStatusRole.allCases
        for i in 0..<4 {
            for a in 0..<ruoli.count {
                for b in (a + 1)..<ruoli.count {
                    let d = EMPalette.accento(ruoli[a]).tutteLeVarianti[i]
                        .deltaE(to: EMPalette.accento(ruoli[b]).tutteLeVarianti[i])
                    #expect(d >= 25.0,
                            "\(ruoli[a])/\(ruoli[b]) \(nomi[i]): ΔE \(d) sotto 25")
                }
            }
        }
    }

    @Test func chromaticRolesActuallyLookLikeAColour() {
        for ruolo in EMStatusRole.allCases where ruolo != .neutro {
            for (i, rgb) in EMPalette.accento(ruolo).tutteLeVarianti.enumerated() {
                #expect(rgb.chroma >= 45.0, "\(ruolo) \(nomi[i]): cromaticità \(rgb.chroma)")
            }
        }
    }

    @Test func greyIsTheOnlyGrey() {
        for rgb in EMPalette.accento(.neutro).tutteLeVarianti {
            #expect(rgb.chroma < 1.0)
        }
    }
}
