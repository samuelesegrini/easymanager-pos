import Foundation
import Testing
import EMCore
@testable import EasyManager

/// La coda offline (spec §3), che la review trasversale ha trovato costruita,
/// testata e mai collegata a niente.
struct OfflineOrderQueueTests {
    @Test func queuesOnlyWhenTheNetworkIsTheProblem() {
        // Rete assente: la comanda va salvata per dopo.
        #expect(OfflineOrderQueue.isConnectivity(URLError(.notConnectedToInternet)))
        #expect(OfflineOrderQueue.isConnectivity(URLError(.cannotConnectToHost)))
        #expect(OfflineOrderQueue.isConnectivity(URLError(.timedOut)))
    }

    @Test func neverQueuesABusinessRefusal() {
        // Un rifiuto di merito non si accoda: riproverebbe all'infinito una
        // comanda che il server ha respinto per un motivo che non cambia da solo
        // (piatto esaurito, variante inesistente).
        struct Rifiuto: Error { let messaggio = "piatto esaurito" }
        #expect(!OfflineOrderQueue.isConnectivity(Rifiuto()))
        #expect(!OfflineOrderQueue.isConnectivity(OrderSubmissionErrorStub.rejected))
    }

    @Test func thePayloadCarriesExactlyWhatSubmitNeeds() throws {
        let payload = PendingOrderPayload(
            submissionId: UUID(), tableId: UUID(), covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: UUID(), quantity: 2)])
        let data = try JSONEncoder().encode(payload)
        let back = try JSONDecoder().decode(PendingOrderPayload.self, from: data)
        #expect(back.covers == payload.covers)
        #expect(back.lines.count == 1)
        #expect(back.submissionId == payload.submissionId)   // l'identità che rende sicuro il retry
    }
}

private enum OrderSubmissionErrorStub: Error { case rejected }
