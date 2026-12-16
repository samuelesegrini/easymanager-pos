import Foundation
import Testing
@testable import EMKitchenDisplay
import EMKitchenDisplayTesting

/// Il passe non deve mai fallire in silenzio (spec §10).
///
/// Regressione della review trasversale: `advance` usava `try?` e la board non
/// aveva un canale d'errore, quindi il cuoco toccava «pronta», la scrittura
/// falliva e la riga tornava com'era senza dire niente.
///
/// Non serve un database: basta un client puntato su una porta dove non risponde
/// nessuno — è esattamente lo scenario "rete giù durante il servizio".
@MainActor
struct KitchenErrorChannelTests {
    private func unreachableBoard() -> KitchenBoard {
        KitchenBoard(data: UnavailableKitchenData(), department: "cucina")
    }

    @Test func aFailedRefreshSaysSoInsteadOfPretendingTheBoardIsEmpty() async {
        let board = unreachableBoard()
        await board.start()
        #expect(board.lastError != nil)
        #expect(board.lines.isEmpty)          // non inventa righe
    }

    @Test func aTapThatDidNotWorkNamesTheDishThatDidNotMove() async {
        let board = unreachableBoard()
        let line = KitchenLine.preview("Frittura", status: .inviata)
        await board.advance(line)
        let error = board.lastError ?? ""
        // Il messaggio dice QUALE piatto non è stato aggiornato: al passe ci sono
        // dieci righe, "errore" e basta non aiuterebbe.
        #expect(error.contains("Frittura"))
    }

    @Test func dismissingClearsTheMessage() async {
        let board = unreachableBoard()
        await board.start()
        #expect(board.lastError != nil)
        board.dismissError()
        #expect(board.lastError == nil)
    }
}

private struct UnavailableKitchenData: KitchenData {
    func updates(department: String) -> AsyncStream<KitchenUpdate> {
        AsyncStream { continuation in
            continuation.yield(.stale(nil, .unavailable))
            continuation.finish()
        }
    }

    func advance(
        lineID: UUID,
        to status: OrderLineStatus
    ) async throws(KitchenDataFailure) {
        throw .unavailable
    }
}

private struct ScriptedKitchenData: KitchenData {
    let stream: AsyncStream<KitchenUpdate>

    func updates(department: String) -> AsyncStream<KitchenUpdate> { stream }

    func advance(
        lineID: UUID,
        to status: OrderLineStatus
    ) async throws(KitchenDataFailure) {}
}

@MainActor
@Test func typedUpdatesPreserveTicketsAndExposeStaleness() async {
    let line = KitchenLine.preview("Frittura", status: .inviata)
    let snapshot = KitchenSnapshot(lines: [line])
    let (stream, continuation) = AsyncStream.makeStream(of: KitchenUpdate.self)
    continuation.yield(.current(snapshot))
    continuation.yield(.stale(snapshot, .unavailable))

    let board = KitchenBoard(data: ScriptedKitchenData(stream: stream), department: "cucina")
    await board.start()
    await Task.yield()

    #expect(board.lines == [line])
    #expect(board.isStale)
    #expect(board.lastFailure == .unavailable)
    board.stop()
}

@Test func cancelledMutationPreservesUncertainCommitState() {
    #expect(KitchenDataFailure.mutationMayHaveCommitted.mutationDisposition == .mayHaveCommitted)
    #expect(KitchenDataFailure.cancelled.mutationDisposition == .notSent)
}
