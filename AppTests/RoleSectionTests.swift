import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Il ripristino di scena è la logica dello shell che vale la pena bloccare: cosa
/// si riapre, e cosa succede quando ciò che era salvato non vale più.
@Suite struct RoleSectionRestoreTests {
    @Test func restoresASavedSectionOfTheRole() {
        #expect(RoleSection.restored("comande", role: .sala) == .comandeAperte)
    }

    @Test func nothingSavedOpensTheFirstSection() {
        #expect(RoleSection.restored("", role: .sala) == .sala)
        #expect(RoleSection.restored("", role: .admin) == .hardware)
    }

    @Test func aSectionOfAnotherRoleFallsBack() {
        // Postazione riconfigurata da cassa a sala: "incasso" non è più suo.
        #expect(RoleSection.restored("incasso", role: .sala) == .sala)
    }

    @Test func rubbishFallsBack() {
        #expect(RoleSection.restored("bogus", role: .cassa) == .incasso)
    }

    @Test func searchIsForSalaAndAdminOnly() {
        #expect(RoleSection.forRole(.sala).contains(.cerca))
        #expect(RoleSection.forRole(.admin).contains(.cerca))
        #expect(!RoleSection.forRole(.cassa).contains(.cerca))
        #expect(!RoleSection.forRole(.cucina).contains(.cerca))
    }

    @Test func theTillReachesTheOpenOrdersButOpensOnTheReport() {
        // Lo storno lo fa spesso la cassa: le serve la stessa lista della sala.
        #expect(RoleSection.forRole(.cassa).contains(.comandeAperte))
        #expect(RoleSection.forRole(.cassa).first == .incasso)
    }

    @Test func onlySearchCarriesTheSystemSearchRole() {
        for section in RoleSection.allCases where section != .cerca {
            #expect(section.tabRole == nil)
        }
        #expect(RoleSection.cerca.tabRole == .search)
    }
}
