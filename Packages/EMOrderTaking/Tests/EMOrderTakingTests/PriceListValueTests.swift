import Foundation
import Testing
@testable import EMOrderTaking

@Suite("Valori listino")
struct PriceListValueTests {
    @Test("L'orario di servizio rifiuta componenti fuori intervallo")
    func serviceTimeRejectsInvalidComponents() {
        #expect(throws: PriceListValueError.invalidTime) {
            _ = try ServiceTime(hour: 24, minute: 0)
        }
        #expect(throws: PriceListValueError.invalidTime) {
            _ = try ServiceTime(hour: 18, minute: 60)
        }
    }

    @Test("La decodifica non può aggirare l'invariante dell'orario")
    func decodingRejectsInvalidServiceTimes() {
        let payload = Data(#"{"hour":24,"minute":0,"second":0}"#.utf8)
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(ServiceTime.self, from: payload)
        }
    }

    @Test("I giorni della settimana sono valori ISO tipizzati")
    func serviceWeekdaysUseISOValues() {
        #expect(ServiceWeekday.monday.rawValue == 1)
        #expect(ServiceWeekday.sunday.rawValue == 7)
    }
}
