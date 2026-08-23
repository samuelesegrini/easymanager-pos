import Foundation
import Testing
import EMCoreDomain
import EMCore
@testable import EMFloorPlanManager

/// L'adapter su EMCore traduce il vocabolario al confine: la sala non deve
/// conoscere ``EMCoreError`` per sapere che non è aggiornata.
@Suite("EMCoreFloorPlanData")
struct EMCoreFloorPlanDataTests {
    @Test("Un backend irraggiungibile arriva come stale con fallimento di feature")
    func unreachableBackendArrivesStale() async {
        let data = EMCoreFloorPlanData(tables: EMCoreClient.unavailable.tables)

        var updates: [FloorPlanUpdate] = []
        for await update in data.updates() { updates.append(update) }

        #expect(updates == [.stale(nil, .unavailable)])
    }

    /// Uno stato stale senza spiegazione è indistinguibile da una sala vuota:
    /// il messaggio è ciò che il cameriere legge davanti a una mappa ferma.
    @Test("Il fallimento sa dirsi all'operatore")
    func staleFailureExplainsItself() {
        #expect(!FloorPlanDataFailure.unavailable.displayMessage.isEmpty)
    }
}
