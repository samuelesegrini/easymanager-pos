import Foundation

/// Una scrittura in attesa di essere spedita al server, persistita su disco.
///
/// L'unità della ``PendingWriteQueue``: un payload già serializzato più
/// l'etichetta che dice a un ``WriteSender`` dove instradarlo.
public struct PendingWrite: Codable, Sendable, Equatable {
    public let id: UUID
    /// Etichetta dell'operazione (es. "order.insert"): il sender la usa per
    /// instradare il payload alla tabella/RPC giusta.
    public let kind: String
    /// Il corpo dell'operazione, già serializzato.
    public let payload: Data
    /// L'istante in cui la scrittura è stata accodata; fissa l'ordine FIFO.
    public let createdAt: Date

    /// Crea una scrittura in attesa.
    public init(id: UUID, kind: String, payload: Data, createdAt: Date) {
        self.id = id
        self.kind = kind
        self.payload = payload
        self.createdAt = createdAt
    }
}

/// Chi sa spedire al server una ``PendingWrite`` estratta dalla coda.
///
/// Astrae la destinazione: la ``PendingWriteQueue`` non sa se dietro c'è una
/// tabella o una RPC, chiama solo ``send(_:)`` e rimuove l'elemento se non solleva.
public protocol WriteSender: Sendable {
    /// Spedisce una scrittura al server.
    /// - Parameter write: L'operazione in attesa da inviare.
    /// - Throws: Un errore se l'invio fallisce: la coda lo tratterrà e riproverà.
    func send(_ write: PendingWrite) async throws
}

/// Coda FIFO su disco: enqueue → persist → flush. Al primo errore il flush si
/// ferma e riprova alla chiamata successiva (spec §3: niente merge, coda e basta).
public actor PendingWriteQueue {
    private var queue: [PendingWrite]
    private let fileURL: URL
    private let sender: WriteSender

    /// Crea la coda, ripristinando dallo storage su disco se esiste già.
    ///
    /// Se il file di coda è illeggibile viene spostato con estensione `.corrupt`
    /// e ``lastPersistError`` ne conserva la causa, così una coda corrotta non
    /// resta ad autodistruggersi al primo salvataggio.
    /// - Parameters:
    ///   - sender: Chi spedisce al server gli elementi estratti.
    ///   - fileURL: Il file su cui persistere la coda.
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

    /// Quante scritture sono ancora in coda, non spedite.
    public var pendingCount: Int { queue.count }

    /// Ultimo errore di lettura o salvataggio su disco, `nil` se l'ultimo è riuscito.
    /// La UI lo mostra: una coda che non si persiste significa comande perse al riavvio.
    public private(set) var lastPersistError: (any Error)?

    /// Accoda una scrittura e la persiste subito su disco.
    /// - Parameter write: L'operazione da mettere in coda.
    public func enqueue(_ write: PendingWrite) {
        queue.append(write)
        persist()
    }

    /// Prova a spedire la coda in ordine, fermandosi al primo errore.
    ///
    /// Spedisce dal più vecchio; ogni elemento riuscito viene rimosso e la coda
    /// ripersistita. Al primo fallimento (offline, server giù) si ferma e
    /// riproverà alla chiamata successiva — nessun merge, solo FIFO.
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
