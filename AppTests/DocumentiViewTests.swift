import Testing
import Foundation
import EMCore
@testable import EasyManager

/// I filtri temporali e i simboli della schermata Documenti, senza montare la view.
@Suite("Documenti fiscali")
struct DocumentiViewTests {
    /// Un istante fisso: un test sul tempo che chiama `Date()` fallisce a
    /// mezzanotte e passa tutto il resto del giorno.
    private var riferimento: Date {
        DateComponents(calendar: .current, timeZone: .current,
                       year: 2026, month: 8, day: 3, hour: 15).date!
    }

    @Test("Oggi è un giorno solo")
    func todayIsOneDay() {
        let (da, a) = DocumentiView.intervallo(.oggi, from: riferimento)
        #expect(Calendar.current.isDate(da, inSameDayAs: riferimento))
        #expect(Calendar.current.isDate(a, inSameDayAs: riferimento))
    }

    @Test("L'ultima settimana copre sette giorni contando oggi")
    func lastWeekIsSevenDays() {
        let (da, a) = DocumentiView.intervallo(.settimana, from: riferimento)
        #expect(Calendar.current.dateComponents([.day], from: da, to: a).day == 6)
    }

    @Test("L'ultimo mese arriva a trenta giorni indietro")
    func lastMonthIsThirtyDays() {
        let (da, a) = DocumentiView.intervallo(.mese, from: riferimento)
        #expect(Calendar.current.dateComponents([.day], from: da, to: a).day == 29)
    }

    @Test("L'intervallo non guarda mai avanti")
    func neverLooksAhead() {
        for periodo in DocumentiView.Periodo.allCases {
            let (da, a) = DocumentiView.intervallo(periodo, from: riferimento)
            #expect(da <= a)
            #expect(a <= riferimento)
        }
    }

    @Test("Un errore di trasmissione si riconosce a colpo d'occhio")
    func failureIsLoud() {
        #expect(DocumentiView.simbolo(.errore) == "exclamationmark.triangle.fill")
        #expect(DocumentiView.simbolo(.ok) == "checkmark.circle.fill")
        // «Non lo so» non deve somigliare a «è andata bene»: tre simboli diversi.
        #expect(DocumentiView.simbolo(.sconosciuto) == "questionmark.circle")
        #expect(Set(TransmissionStatus.allCases.map(DocumentiView.simbolo)).count == 3)
    }
}
