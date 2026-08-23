import Testing
import EMCoreDomain
import EMFloorPlanManager
import EMFloorPlanManagerTesting

/// L'adapter deterministico, guidato come lo guiderebbe chi integra.
@Suite("Doppio della sala")
struct ScriptedFloorPlanDataTests {
    @Test("Uno snapshot autorevole arriva per intero")
    func anAuthoritativeSnapshotArrivesWhole() async {
        let data = ScriptedFloorPlanData(
            snapshot: FloorPlanSnapshot(rooms: [], tables: [])
        )

        var ricevuti: [FloorPlanUpdate] = []
        for await update in data.updates() { ricevuti.append(update) }

        #expect(ricevuti.count == 1)
        if case .current = ricevuti.first { } else { Issue.record("atteso .current") }
    }

    @Test("Lo stato stale si disegna senza staccare un cavo")
    func theStaleStateNeedsNoUnpluggedCable() async {
        let data = ScriptedFloorPlanData(stale: .unavailable)

        var ricevuti: [FloorPlanUpdate] = []
        for await update in data.updates() { ricevuti.append(update) }

        guard case .stale(let ultimo, let failure) = ricevuti.first else {
            Issue.record("atteso .stale"); return
        }
        #expect(ultimo == nil)
        #expect(failure.displayMessage == FloorPlanDataFailure.unavailable.displayMessage)
    }
}
