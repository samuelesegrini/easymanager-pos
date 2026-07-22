import Foundation

/// Errori che ogni driver deve saper produrre. La sala non deve mai vedere un
/// fallimento muto: ogni caso qui sotto ha un messaggio mostrabile.
public enum HardwareError: Error, Sendable, Equatable {
    case notReachable(host: String)
    /// Indirizzo non utilizzabile: è un errore di anagrafica in `devices`, non
    /// un guasto. Distinto da `notReachable` perché manda a controllare la
    /// riga sbagliata invece che cavi e rete.
    case misconfigured(host: String)
    case paperOut
    case coverOpen
    case deviceBusy
    case rejected(code: String, message: String)
    case malformedResponse(String)

    public var displayMessage: String {
        switch self {
        case .notReachable(let host): "Dispositivo non raggiungibile (\(host))"
        case .misconfigured(let host): "Indirizzo dispositivo non valido (\(host)): correggilo in Dispositivi"
        case .paperOut: "Carta finita"
        case .coverOpen: "Coperchio aperto"
        case .deviceBusy: "Dispositivo occupato"
        case .rejected(let code, let message): "Rifiutato dal dispositivo [\(code)]: \(message)"
        case .malformedResponse(let detail): "Risposta non comprensibile: \(detail)"
        }
    }
}

/// Stampante termica non fiscale: comande e preconti.
public protocol ReceiptPrinter: Sendable {
    func print(_ job: PrintJob) async throws
    /// Verifica raggiungibilità e stato, per il pannello admin.
    func checkHealth() async throws
}

/// Registratore telematico: scontrini e chiusura giornaliera.
public protocol FiscalRegister: Sendable {
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome
    func dailyClose() async throws
    func checkHealth() async throws
}

/// Terminale di pagamento: riceve l'importo e restituisce l'esito.
public protocol PaymentTerminal: Sendable {
    func pay(_ amount: Money) async throws -> PaymentOutcome
}

/// Sorgente di codici a barre / QR (camera oggi, lettori fisici domani).
public protocol BarcodeSource: Sendable {
    var codes: AsyncStream<String> { get }
}
