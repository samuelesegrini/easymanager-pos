import Testing
import Foundation
import EMCoreDomain
import EMKitchenDisplay
import EMKitchenDisplayTesting

/// L'adapter deterministico, guidato come lo guiderebbe chi integra.
@Suite("Doppio della cucina")
struct ScriptedKitchenDataTests {
    @Test("Gli aggiornamenti arrivano nell'ordine scritto")
    func updatesArriveInTheScriptedOrder() async {
        let data = ScriptedKitchenData(script: [
            .stale(nil, .unavailable),
            .current(KitchenSnapshot(lines: []))
        ])

        var ricevuti: [KitchenUpdate] = []
        for await update in data.updates(department: "cucina") { ricevuti.append(update) }

        #expect(ricevuti.count == 2)
        if case .stale = ricevuti.first { } else { Issue.record("primo: atteso .stale") }
        if case .current = ricevuti.last { } else { Issue.record("secondo: atteso .current") }
    }

    @Test("Far avanzare una riga si registra")
    func advancingALineIsRecorded() async throws {
        let data = ScriptedKitchenData(snapshot: KitchenSnapshot(lines: []))
        let riga = UUID()

        try await data.advance(lineID: riga, to: .pronta)

        #expect(data.righeAvanzate.count == 1)
        #expect(data.righeAvanzate.first?.lineID == riga)
        #expect(data.righeAvanzate.first?.status == .pronta)
    }

    @Test("Un avanzamento rifiutato si prova senza un database")
    func aRefusedAdvanceNeedsNoDatabase() async {
        let data = ScriptedKitchenData(
            script: [], failure: .unavailable
        )

        await #expect(throws: KitchenDataFailure.self) {
            try await data.advance(lineID: UUID(), to: .pronta)
        }
        #expect(data.righeAvanzate.isEmpty)
    }
}
