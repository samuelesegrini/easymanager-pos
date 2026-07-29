import Foundation
import EMCore

/// Ciò che serve per rigiocare una comanda: esattamente i parametri di
/// `submitOrder`, niente di più.
///
/// Si accoda **solo la scrittura su database**, non la stampa: il salvataggio è
/// idempotente per `submissionId` (Piano 3) quindi rigiocarlo è sicuro, mentre
/// rigiocare una stampa produrrebbe comande di carta doppie in cucina. Le stampe
/// mancate hanno già la loro strada, la ristampa dal banner della sala.
struct PendingOrderPayload: Codable, Sendable {
    let submissionId: UUID
    let tableId: UUID
    let covers: Int
    let waiterId: UUID?
    let lines: [NewOrderLine]
}

/// Il mittente della coda: riprova la scrittura quando la rete torna.
struct OrderWriteSender: WriteSender {
    let orders: OrderRepository

    func send(_ write: PendingWrite) async throws {
        let payload = try JSONDecoder().decode(PendingOrderPayload.self, from: write.payload)
        _ = try await orders.submitOrder(
            submissionId: payload.submissionId,
            tableId: payload.tableId,
            covers: payload.covers,
            waiterId: payload.waiterId,
            lines: payload.lines)
    }
}

/// La coda delle comande non ancora arrivate al server.
///
/// La spec (§3) la chiama mitigazione irrinunciabile: se la rete cade durante il
/// servizio, la comanda non si perde e non si riscrive a mano. Sta su disco, così
/// sopravvive anche a un riavvio dell'app.
enum OfflineOrderQueue {
    /// Il file della coda, nella cartella di supporto dell'app.
    static var fileURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL.temporaryDirectory
        return base.appendingPathComponent("comande-in-attesa.json")
    }

    static func make(orders: OrderRepository) -> PendingWriteQueue {
        PendingWriteQueue(sender: OrderWriteSender(orders: orders), fileURL: fileURL)
    }

    /// `true` se l'errore è "la rete non c'è", l'unico caso in cui accodare.
    ///
    /// Un rifiuto di merito (piatto esaurito, variante non valida) **non** va in
    /// coda: riproverebbe all'infinito una comanda che il server ha già respinto
    /// per un motivo che non cambia da solo.
    static func isConnectivity(_ error: any Error) -> Bool {
        if error is URLError { return true }
        let text = String(describing: error).lowercased()
        return text.contains("could not connect")
            || text.contains("network connection")
            || text.contains("timed out")
    }
}
