import Foundation
import Testing
import EMIntegrationsKit
@testable import EMTheFork

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
}

struct TheForkParsingTests {
    let driver = TheForkProvider()

    @Test func mapsGuestPartyAndWindow() throws {
        let r = try driver.parseReservation(fixture("reservation"))
        #expect(r.source == "thefork")
        #expect(r.externalRef == "TF-556677")
        #expect(r.customerName == "Anna Bianchi")
        #expect(r.phone == "+39333444555")
        #expect(r.covers == 4)
        #expect(r.note == "tavolo tranquillo")
        // 120 minuti dichiarati -> finestra di due ore
        #expect(r.endsAt.timeIntervalSince(r.startsAt) == 7200)
    }

    @Test func refusesAReservationWithoutIdentity() throws {
        // Senza id non è idempotentabile: un retry creerebbe un doppione.
        #expect(throws: IntegrationError.self) {
            try driver.parseReservation(fixture("reservation_malformed"))
        }
    }
}
