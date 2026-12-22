import EMHardwareKit
import Foundation

/// Perché una conversazione non è arrivata alla risposta.
///
/// La differenza che conta è una: se il messaggio può essere arrivato.
enum ECR17Failure: Error, Equatable {
    /// La connessione non si è aperta, o il messaggio non è partito per intero.
    case notSent
    /// Il terminale ha detto, più volte, di non aver capito il messaggio.
    case refused
    /// Il messaggio è partito e la risposta non è arrivata.
    case noReply
    /// È arrivato qualcosa che non si riesce a leggere.
    case unreadable

    /// `true` se il terminale non può aver eseguito la richiesta.
    var provesNotExecuted: Bool { self == .notSent || self == .refused }
}

/// Una connessione già aperta verso il terminale.
protocol ECR17Link {
    /// Manda tutti i byte. Se lancia, almeno l'ultimo non è partito.
    func send(_ bytes: [UInt8]) throws
    /// Aspetta dei byte fino a `deadline`: `nil` se il tempo è scaduto, un array
    /// vuoto se il terminale ha chiuso.
    func receive(until deadline: ContinuousClock.Instant) throws -> [UInt8]?
}

extension DeviceSocket: ECR17Link {}

/// Una domanda e la sua risposta.
///
/// Un messaggio già partito **non si rimanda mai** per il solo silenzio: su TCP
/// una conferma non si perde, arriva tardi, e un secondo invio sarebbe un secondo
/// pagamento. Si rimanda solo quando il terminale dichiara di non averlo capito.
struct ECR17Session {
    static let attempts = 3

    let link: any ECR17Link
    let mode: ECR17LRCMode
    /// Quanto silenzio sopportare. Ogni messaggio del terminale lo fa ripartire.
    let timeout: Duration
    /// Il limite complessivo: un terminale che ripete «attendere» all'infinito
    /// non deve tenere ferma la cassa.
    let limit: Duration

    /// Manda `payload` e restituisce il primo messaggio che soddisfa `matches`.
    func exchange(
        _ payload: [UInt8],
        expecting matches: (ECR17Message) -> Bool
    ) throws(ECR17Failure) -> ECR17Message {
        var codec = ECR17Codec(mode: mode)
        let frame = codec.frame(payload)
        do { try link.send(frame) } catch { throw .notSent }

        let end = ContinuousClock.now + limit
        var refusals = 0
        var corruptions = 0
        var wasAcknowledged = false
        while true {
            while let event = codec.next() {
                switch event {
                case .acknowledged:
                    wasAcknowledged = true
                case .progress:
                    break
                case .refused:
                    // Dopo una conferma un rifiuto non può riguardare la richiesta.
                    guard !wasAcknowledged else { continue }
                    refusals += 1
                    guard refusals < Self.attempts else { throw .refused }
                    do { try link.send(frame) } catch { throw .refused }
                case .corrupted:
                    corruptions += 1
                    guard corruptions < Self.attempts else { throw .unreadable }
                    try? link.send(codec.control(ECR17Codec.nak))
                case .message(let message):
                    // La risposta vale anche se la conferma non riesce a partire.
                    try? link.send(codec.control(ECR17Codec.ack))
                    // Un terminale può saltare la conferma e rispondere subito.
                    wasAcknowledged = true
                    if matches(message) { return message }
                }
            }
            let received: [UInt8]?
            do {
                received = try link.receive(until: min(ContinuousClock.now + timeout, end))
            } catch { throw .noReply }
            guard let received, !received.isEmpty else { throw .noReply }
            codec.append(received)
        }
    }
}
