import Foundation
import Testing
@testable import EMInventoryManager

struct ExpiryTests {
    // Istante fisso: il semaforo non deve dipendere da quando gira la suite.
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func classifiesByDaysToExpiry() {
        let t = ExpiryThresholds(warningDays: 5)
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(-86_400), now: now, thresholds: t) == .scaduta)
        #expect(ExpiryLevel.of(expiry: now, now: now, thresholds: t) == .vicina)          // scade oggi
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(2 * 86_400), now: now, thresholds: t) == .vicina)
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(5 * 86_400), now: now, thresholds: t) == .vicina)
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(6 * 86_400), now: now, thresholds: t) == .ok)
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(30 * 86_400), now: now, thresholds: t) == .ok)
    }

    @Test func daysCountsWholeCalendarDays() {
        #expect(daysToExpiry(now.addingTimeInterval(3 * 86_400), now: now) == 3)
        #expect(daysToExpiry(now, now: now) == 0)
        #expect(daysToExpiry(now.addingTimeInterval(-2 * 86_400), now: now) == -2)
    }
}
