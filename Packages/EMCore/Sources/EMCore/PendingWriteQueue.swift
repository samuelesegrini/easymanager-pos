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
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            queue = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            queue = try JSONDecoder().decode([PendingWrite].self, from: data)
        } catch {
            queue = []
            lastPersistError = error
            // Il primo enqueue riscrive questo file e azzera lastPersistError:
            // senza spostarlo, delle comande illeggibili non resta niente da
            // recuperare dopo pochi secondi di servizio.
            try? FileManager.default.moveItem(
                at: fileURL, to: fileURL.appendingPathExtension("corrupt")
            )
        }
    }

    public var pendingCount: Int { queue.count }

    /// Ultimo errore di lettura o salvataggio su disco, `nil` se l'ultimo è riuscito.
    /// La UI lo mostra: una coda che non si persiste significa comande perse al riavvio.
    public private(set) var lastPersistError: (any Error)?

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
        do {
            try JSONEncoder().encode(queue).write(to: fileURL, options: .atomic)
            lastPersistError = nil
        } catch {
            lastPersistError = error
        }
    }
}
