import Foundation
import Testing
@testable import EMKitchenDisplay
import EMKitchenDisplayTesting

/// Le portate che aspettano la chiamata della sala.
struct HeldCourseTests {
    @Test func heldLinesAreNotWorkToDo() {
        let lines = [
            KitchenLine.preview("Frittura", qty: 2),
            KitchenLine.preview("Frittura", qty: 6, course: 2, held: true),
        ]
        #expect(kitchenAggregates(from: lines).map(\.totalQuantity) == [2])
    }

    @Test func overviewCountsHeldLinesApartAndIgnoresTheirWait() {
        let now = Date(timeIntervalSinceNow: 0)
        let overview = kitchenOverview(from: [
            .preview("Primo", ageSeconds: 60),
            .preview("Secondo", course: 2, ageSeconds: 5_000, held: true),
        ], now: now)
        #expect(overview.inviate == 1)
        #expect(overview.inAttesa == 1)
        #expect(overview.oldestWaitSeconds < 120)
    }

    @Test func theWaitStartsWhenTheCourseIsCalled() {
        let ordered = Date(timeIntervalSince1970: 1_000), called = Date(timeIntervalSince1970: 3_000)
        let line = KitchenLine(
            id: UUID(), orderId: UUID(), itemName: "Tagliata", quantity: 1, variants: [], note: nil,
            department: "cucina", course: 2, status: .inviata, createdAt: ordered, channel: .sala,
            orderOpenedAt: ordered, tableName: "1", firedAt: called)
        #expect(line.waitingSince == called)
        #expect(kitchenOverview(from: [line], now: called).oldestWaitSeconds == 0)
    }

    @Test func aTicketSplitsIntoCoursesInServingOrder() throws {
        let order = UUID()
        let ticket = try #require(kitchenTickets(from: [
            .preview("Tagliata", course: 2, order: order, held: true),
            .preview("Lasagne", course: 1, order: order),
        ]).first)
        #expect(ticket.courses.map(\.number) == [1, 2])
        #expect(ticket.courses.map(\.isHeld) == [false, true])
    }

    @Test func linesEncodedBeforeCoursesStillDecode() throws {
        let line = KitchenLine.preview("Frittura")
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(line)) as? [String: Any])
        json["held"] = nil
        let decoded = try JSONDecoder().decode(
            KitchenLine.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!decoded.isHeld)
        #expect(decoded.waitingSince == decoded.createdAt)
    }
}

@MainActor
struct KitchenBoardUndoTests {
    @Test func aServedLineCanBeTakenBack() async {
        let data = ScriptedKitchenData(script: [])
        let board = KitchenBoard(data: data, department: "cucina")
        let line = KitchenLine.preview("Frittura", status: .pronta)

        await board.advance(line)
        #expect(board.undoableTap == .init(line: line, status: .servita))
        await board.undoLastTap()

        #expect(data.righeAnnullate.map(\.lineID) == [line.id])
        #expect(data.righeAnnullate.map(\.from) == [.servita])
        #expect(data.righeAnnullate.map(\.to) == [.pronta])
        #expect(board.undoableTap == nil)
        board.stop()
    }

    @Test func tapsAreTakenBackFromTheLastOne() async {
        let data = ScriptedKitchenData(script: [])
        let board = KitchenBoard(data: data, department: "cucina")
        let first = KitchenLine.preview("Primo"), second = KitchenLine.preview("Secondo")

        await board.advance(first)
        await board.advance(second)
        await board.undoLastTap()
        await board.undoLastTap()
        await board.undoLastTap()

        #expect(data.righeAnnullate.map(\.lineID) == [second.id, first.id])
        board.stop()
    }

    @Test func aFailedTapLeavesNothingToUndo() async {
        let data = ScriptedKitchenData(script: [])
        data.fail(with: .unavailable)
        let board = KitchenBoard(data: data, department: "cucina")
        await board.advance(.preview("Frittura"))
        #expect(board.undoableTap == nil)
    }

    @Test func aFailedUndoCanBeRetriedUnlessTheLineMoved() async {
        let data = ScriptedKitchenData(script: [])
        let board = KitchenBoard(data: data, department: "cucina")
        await board.advance(.preview("Frittura"))

        data.fail(with: .unavailable)
        await board.undoLastTap()
        #expect(board.undoableTap != nil)
        #expect(board.lastError?.contains("Frittura") == true)

        data.fail(with: .lineChanged)
        await board.undoLastTap()
        #expect(board.undoableTap == nil)
        #expect(board.lastError?.contains("un'altra postazione") == true)
        board.stop()
    }

    @Test func aHeldLineDoesNotMove() async {
        let data = ScriptedKitchenData(script: [])
        let board = KitchenBoard(data: data, department: "cucina")
        await board.advance(.preview("Tagliata", course: 2, held: true))
        #expect(data.righeAvanzate.isEmpty)
        #expect(board.undoableTap == nil)
    }

    @Test func previousIsTheOppositeOfNext() {
        for status in OrderLineStatus.allCases {
            #expect(status.next.map(\.previous) ?? status == status)
        }
        #expect(OrderLineStatus.inviata.previous == nil)
    }
}

@MainActor
struct KitchenArrivalTests {
    private func arrivals(_ snapshots: [[KitchenLine]]) async -> Int {
        let (stream, continuation) = AsyncStream.makeStream(of: KitchenUpdate.self)
        let board = KitchenBoard(data: StreamedKitchenData(stream: stream), department: "cucina")
        for lines in snapshots { continuation.yield(.current(KitchenSnapshot(lines: lines))) }
        continuation.finish()
        await board.start()
        for _ in 0..<200 where board.lines != snapshots.last {
            try? await Task.sleep(for: .milliseconds(5))
        }
        board.stop()
        return board.arrivals
    }

    @Test func aCalledCourseRingsOnceAndOnlyWhenCalled() async {
        let waiting = KitchenLine.preview("Tagliata", course: 2, held: true)
        let called = KitchenLine(
            id: waiting.id, orderId: waiting.orderId, itemName: waiting.itemName, quantity: 1,
            variants: [], note: nil, department: "cucina", course: 2, status: .inviata,
            createdAt: waiting.createdAt, channel: .sala, orderOpenedAt: waiting.orderOpenedAt,
            tableName: waiting.tableName, firedAt: .now)
        #expect(await arrivals([[], [waiting]]) == 0)
        #expect(await arrivals([[waiting], [called], [called]]) == 1)
    }

    @Test func theFirstTicketOnAnEmptyBoardRings() async {
        #expect(await arrivals([[], [.preview("Frittura")]]) == 1)
    }

    @Test func aLineTakenBackIsNotANewTicket() async {
        let line = KitchenLine.preview("Frittura", status: .pronta)
        #expect(await arrivals([[line], [], [line]]) == 0)
    }
}

private struct StreamedKitchenData: KitchenData {
    let stream: AsyncStream<KitchenUpdate>
    func updates(department: String) -> AsyncStream<KitchenUpdate> { stream }
    func advance(lineID: UUID, to status: OrderLineStatus) async throws(KitchenDataFailure) {}
}
