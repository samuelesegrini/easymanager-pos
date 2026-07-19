import Foundation

public struct PendingWrite: Codable, Sendable, Equatable {
    public let id: UUID
    /// Etichetta dell'operazione (es. "order.insert"): il sender la usa per
    /// instradare il payload alla tabella/RPC giusta.
    public let kind: String
    public let payload: Data
    public let createdAt: Date

    public init(id: UUID, kind: String, payload: Data, createdAt: Date) {
        self.id = id
        self.kind = kind
        self.payload = payload
        self.createdAt = createdAt
    }
}

public protocol WriteSender: Sendable {
    func send(_ write: PendingWrite) async throws
}

/// Coda FIFO su disco: enqueue → persist → flush. Al primo errore il flush si
/// ferma e riprova alla chiamata successiva (spec §3: niente merge, coda e basta).
public actor PendingWriteQueue {
    private var queue: [PendingWrite]
    private let fileURL: URL
    private let sender: WriteSender

    public init(sender: WriteSender, fileURL: URL) {
        self.sender = sender
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([PendingWrite].self, from: data) {
            queue = saved
        } else {
            queue = []
        }
    }

    public var pendingCount: Int { queue.count }

    public func enqueue(_ write: PendingWrite) {
        queue.append(write)
        persist()
    }

    public func flush() async {
        while let next = queue.first {
            do {
                try await sender.send(next)
                queue.removeFirst()
                persist()
            } catch {
                break // offline o server giù: si riproverà
            }
        }
    }

    private func persist() {
        try? JSONEncoder().encode(queue).write(to: fileURL, options: .atomic)
    }
}
