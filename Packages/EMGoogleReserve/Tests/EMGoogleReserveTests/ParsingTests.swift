import Foundation
import Testing
import EMIntegrationsKit
@testable import EMGoogleReserve

struct GoogleReserveParsingTests {
    let driver = GoogleReserveProvider()

    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    @Test func decodesEpochSecondsGivenAsStrings() throws {
        let r = try driver.parseReservation(fixture("booking"))
        #expect(r.source == "google")
        #expect(r.externalRef == "GR-889900")
        #expect(r.customerName == "Luca Neri")
        #expect(r.covers == 2)
        #expect(r.startsAt == Date(timeIntervalSince1970: 1_787_328_000))
        #expect(r.endsAt.timeIntervalSince(r.startsAt) == 5400)
    }

    @Test func refusesGarbage() {
        #expect(throws: IntegrationError.self) {
            try driver.parseReservation(Data("{}".utf8))
        }
    }
}
