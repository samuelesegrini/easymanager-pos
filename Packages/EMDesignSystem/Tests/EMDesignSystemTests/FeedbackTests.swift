import Testing
@testable import EMDesignSystem

/// Le decisioni di ``EMFeedbackOccasion`` e i valori di default di
/// ``EMFeedbackSettings``: quel poco che si può provare senza costruire una
/// view.
///
/// `EMFeedbackModifier`/`View.emFeedback` non hanno un test qui apposta:
/// aptica, pulsazione e riproduzione con `AVAudioPlayer` sono comportamento a
/// runtime legato a una gerarchia di view SwiftUI (richiedono `@Environment`,
/// `@State`, `.sensoryFeedback`, un `Task` che dorme 450 ms), non logica pura
/// da chiamare in isolamento. Un test che costruisse quella gerarchia solo per
/// affermare che compila non discriminerebbe nulla — sarebbe la stessa
/// asserzione-che-non-può-fallire che questo file esiste per evitare altrove.
struct FeedbackTests {
    /// L'iPad in cucina non ha il Taptic Engine: `.richiamo`, `.irreversibile`
    /// ed `.errore` sono le tre occasioni che devono farsi sentire lo stesso,
    /// come suono. Se questa mappa si rompesse silenziosamente, la cucina
    /// perderebbe comande senza che nessuno se ne accorga.
    @Test func onlyIrreversibleErrorAndKitchenCallOccasionsSound() {
        #expect(EMFeedbackOccasion.richiamo.suona)
        #expect(EMFeedbackOccasion.irreversibile.suona)
        #expect(EMFeedbackOccasion.errore.suona)
        #expect(!EMFeedbackOccasion.confermato.suona)
        #expect(!EMFeedbackOccasion.avanzato.suona)
    }

    /// Un annuncio vuoto è silenzio per chi usa VoiceOver; due occasioni con
    /// lo stesso annuncio renderebbero ambiguo cosa è appena successo.
    @Test func everyOccasionHasANonEmptyDistinctAnnouncement() {
        let annunci = EMFeedbackOccasion.allCases.map { $0.annuncio }
        for annuncio in annunci {
            #expect(!annuncio.isEmpty)
        }
        #expect(Set(annunci).count == annunci.count)
    }

    /// Ciò che vale prima che la postazione sia configurata: una postazione
    /// muta per sbaglio è peggio di una rumorosa.
    @Test func defaultSettingsAreFullyOnAtEightyPercentVolume() {
        let predefinite = EMFeedbackSettings.predefinite
        #expect(predefinite.soundEnabled)
        #expect(predefinite.hapticsEnabled)
        #expect(predefinite.volume == 80)
    }
}
