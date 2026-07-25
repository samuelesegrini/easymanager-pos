import Foundation
import Testing
@testable import EasyManager

/// Il parsing degli URL è il contratto dei deep link: qui si bloccano lo schema,
/// le sezioni valide e il round-trip degli identificativi.
@Suite struct DeeplinkTests {
    @Test func parsesKnownSections() {
        #expect(Deeplink(url: URL(string: "easymanager://incasso")!) == .section(.incasso))
        #expect(Deeplink(url: URL(string: "easymanager://comande")!) == .section(.comandeAperte))
    }

    @Test func rejectsForeignScheme() {
        #expect(Deeplink(url: URL(string: "https://incasso")!) == nil)
    }

    @Test func rejectsUnknownSection() {
        #expect(Deeplink(url: URL(string: "easymanager://bogus")!) == nil)
    }

    @Test func everySectionRoundTripsThroughItsID() {
        for section in RoleSection.allCases {
            #expect(RoleSection(deeplinkID: section.deeplinkID) == section)
        }
    }
}
