import Foundation
import Testing
@testable import EMCore

/// Sender finto: fallisce finché `failing` è true, registra i successi.
actor FakeSender: WriteSender {
    var failing: Bool
    var sent: [PendingWrite] = []
    init(failing: Bool) { self.failing = failing }
    func setFailing(_ f: Bool) { failing = f }
    func send(_ write: PendingWrite) async throws {
        if failing { throw URLError(.notConnectedToInternet) }
        sent.append(write)
    }
}

func tempFile() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("queue-\(UUID().uuidString).json")
}

func makeWrite(_ kind: String) -> PendingWrite {
    PendingWrite(id: UUID(), kind: kind, payload: Data("{}".utf8), createdAt: .now)
}

@Test func keepsWritesWhileOfflineThenDrainsInOrder() async throws {
    let sender = FakeSender(failing: true)
    let q = PendingWriteQueue(sender: sender, fileURL: tempFile())
    await q.enqueue(makeWrite("a"))
    await q.enqueue(makeWrite("b"))
    await q.flush()
    #expect(await q.pendingCount == 2)

    await sender.setFailing(false)
    await q.flush()
    #expect(await q.pendingCount == 0)
    #expect(await sender.sent.map(\.kind) == ["a", "b"])
}

@Test func reportsPersistFailureInsteadOfSwallowingIt() async throws {
    // Cartella inesistente: la scrittura su disco deve fallire.
    let unwritable = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/queue.json")
    let q = PendingWriteQueue(sender: FakeSender(failing: false), fileURL: unwritable)
    await q.enqueue(makeWrite("a"))
    #expect(await q.lastPersistError != nil)
}

@Test func clearsPersistErrorAfterSuccessfulWrite() async throws {
    let q = PendingWriteQueue(sender: FakeSender(failing: false), fileURL: tempFile())
    await q.enqueue(makeWrite("a"))
    #expect(await q.lastPersistError == nil)
}

@Test func persistsAcrossInstances() async throws {
    let file = tempFile()
    let q1 = PendingWriteQueue(sender: FakeSender(failing: true), fileURL: file)
    await q1.enqueue(makeWrite("sopravvive"))

    let sender = FakeSender(failing: false)
    let q2 = PendingWriteQueue(sender: sender, fileURL: file)
    await q2.flush()
    #expect(await sender.sent.map(\.kind) == ["sopravvive"])
}

@Test func reportsCorruptedQueueInsteadOfSilentlyDroppingIt() async throws {
    let file = tempFile()
    let corrupted = Data("not-json".utf8)
    try corrupted.write(to: file)

    let q = PendingWriteQueue(sender: FakeSender(failing: false), fileURL: file)

    #expect(await q.pendingCount == 0)
    #expect(await q.lastPersistError != nil)
    // Il primo enqueue riscrive il file e azzera l'errore: se la coda
    // illeggibile restasse lì, in pochi secondi non ci sarebbe piu' niente
    // da recuperare.
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(try Data(contentsOf: file.appendingPathExtension("corrupt")) == corrupted)

    await q.enqueue(makeWrite("dopo-il-guasto"))
    #expect(await q.lastPersistError == nil)
    #expect(try Data(contentsOf: file.appendingPathExtension("corrupt")) == corrupted,
            "la coda illeggibile deve sopravvivere alle scritture successive")
}
