import Foundation
import Testing
import EMCore

/// Il calcolo dell'istantanea (liberi/totale) è l'unica logica del ponte col
/// widget: la scrittura e la lettura sono solo I/O su UserDefaults.
@Suite struct SalaSnapshotTests {
    private func table(occupied: Bool) -> TableStatus {
        TableStatus(tableId: UUID(), roomId: UUID(), name: "T", seats: 2,
                    posX: 0, posY: 0, shape: "square", orderId: occupied ? UUID() : nil,
                    covers: occupied ? 2 : nil, openedAt: nil, occupied: occupied)
    }

    @Test func countsFreeAndTotal() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let snap = SalaSnapshotStore.snapshot(
            from: [table(occupied: false), table(occupied: true), table(occupied: false)],
            now: now)
        #expect(snap.freeTables == 2)
        #expect(snap.totalTables == 3)
        #expect(snap.updatedAt == now)
    }

    @Test func emptyIsZero() {
        let snap = SalaSnapshotStore.snapshot(from: [], now: Date(timeIntervalSince1970: 0))
        #expect(snap.freeTables == 0)
        #expect(snap.totalTables == 0)
    }
}
