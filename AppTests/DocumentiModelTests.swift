import Testing
import Foundation
import EMCore
import EMCoreDomain
import EMDesignSystem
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
        let (da, a) = DocumentiModel.intervallo(.oggi, from: riferimento)
        #expect(Calendar.current.isDate(da, inSameDayAs: riferimento))
        #expect(Calendar.current.isDate(a, inSameDayAs: riferimento))
    }

    @Test("L'ultima settimana copre sette giorni contando oggi")
    func lastWeekIsSevenDays() {
        let (da, a) = DocumentiModel.intervallo(.settimana, from: riferimento)
        #expect(Calendar.current.dateComponents([.day], from: da, to: a).day == 6)
    }

    @Test("L'ultimo mese arriva a trenta giorni indietro")
    func lastMonthIsThirtyDays() {
        let (da, a) = DocumentiModel.intervallo(.mese, from: riferimento)
        #expect(Calendar.current.dateComponents([.day], from: da, to: a).day == 29)
    }

    @Test("L'intervallo non guarda mai avanti")
    func neverLooksAhead() {
        for periodo in DocumentiModel.Periodo.allCases {
            let (da, a) = DocumentiModel.intervallo(periodo, from: riferimento)
            #expect(da <= a)
            #expect(a <= riferimento)
        }
    }

    /// L'asserzione e' la stessa di prima; e' cambiato dove vive la risposta.
    ///
    /// DocumentiView aveva un proprio `simbolo(_:)` e un proprio `colore(_:)`,
    /// cioe' una copia del vocabolario degli esiti che poteva divergere da
    /// quella vera senza che niente lo dicesse. Ora c'e' un posto solo, e il
    /// test interroga quello.
    @Test("Un errore di trasmissione si riconosce a colpo d'occhio")
    func failureIsLoud() {
        #expect(EMStatus(transmission: .errore).role == .urgenza)
        #expect(EMStatus(transmission: .ok).role == .quiete)
        // «Non lo so» non deve somigliare a «è andata bene»: tre simboli diversi.
        let simboli = TransmissionStatus.allCases.map { EMStatus(transmission: $0).symbol }
        #expect(Set(simboli).count == 3)
        // E nessuno dei tre e' muto: il lettore deve poterli annunciare.
        for stato in TransmissionStatus.allCases {
            #expect(!EMStatus(transmission: stato).label.isEmpty)
        }
    }
}
