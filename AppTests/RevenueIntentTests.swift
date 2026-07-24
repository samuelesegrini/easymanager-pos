import Foundation
import Testing
@testable import EasyManager

/// La formattazione dell'incasso (centesimi → euro) è l'unica logica pura
/// dell'intent; l'aggregazione vive nell'RPC `revenue_today` lato database.
@Suite struct RevenueSummaryTests {
    @Test func formatsCentsAsEuro() {
        #expect(revenueSummary(cents: 123450) == "Incasso di oggi: € 1234,50.")
    }

    @Test func zeroWhenNothingClosed() {
        #expect(revenueSummary(cents: 0) == "Incasso di oggi: € 0,00.")
    }

    @Test func padsSingleDigitCents() {
        #expect(revenueSummary(cents: 905) == "Incasso di oggi: € 9,05.")
    }
}
