import Foundation

/// Un guasto o un rifiuto proveniente da un'integrazione esterna, con un messaggio
/// pronto per l'operatore.
///
/// Stessa filosofia di `EMHardwareKit.HardwareIssue`: un'integrazione non fallisce
/// mai in silenzio, perché ciò che arriva da fuori è esattamente ciò che non
/// controlli. Chi riceve un errore deve poter dire all'operatore cosa è successo.
public enum IntegrationError: Error, Sendable, Equatable {
    /// Il payload non ha la forma attesa: campo mancante o tipo sbagliato.
    case malformedPayload(String)
    /// Il portale ha citato un piatto che non è mappato sul nostro menù.
    case unknownItem(String)
    /// Manca la configurazione (credenziali, endpoint): l'integrazione non è accesa.
    case notConfigured
    /// Il portale ha rifiutato la nostra chiamata.
    case rejected(String)
    /// Il portale non risponde.
    case notReachable(String)

    /// Il messaggio da mostrare all'operatore, in italiano.
    public var displayMessage: String {
        switch self {
        case .malformedPayload(let detail):
            "Messaggio del portale non comprensibile: \(detail)"
        case .unknownItem(let ref):
            "Piatto non riconosciuto dal listino: \(ref). Mappalo in Integrazioni."
        case .notConfigured:
            "Integrazione non configurata: mancano le credenziali del portale."
        case .rejected(let reason):
            "Il portale ha rifiutato: \(reason)"
        case .notReachable(let host):
            "Portale non raggiungibile (\(host))"
        }
    }
}

/// Un canale delivery (Deliverect, e domani chiunque altro).
///
/// Volutamente piccolo, come i protocolli hardware: tradurre un payload in un
/// ordine, e rimandare indietro lo stato. Aggiungere un canale = un package che
/// implementa questo, nient'altro da toccare.
public protocol DeliveryProvider: Sendable {
    /// Il nome del canale, usato come `source` negli import e nel diario eventi.
    var source: String { get }

    /// Traduce il payload del portale in un ordine del nostro dominio.
    /// - Throws: ``IntegrationError/malformedPayload(_:)`` se il payload non è
    ///   interpretabile — mai un ordine mezzo vuoto.
    func parseOrder(_ payload: Data) throws -> ExternalOrder

    /// Comunica al portale come è andata.
    /// - Throws: ``IntegrationError`` se il portale rifiuta o non risponde.
    func send(_ state: ExternalOrderState, for externalRef: String) async throws
}

/// Un portale di prenotazioni (TheFork, Reserve with Google).
public protocol BookingProvider: Sendable {
    /// Il nome del portale, usato come `source`.
    var source: String { get }

    /// Traduce il payload del portale in una prenotazione del nostro dominio.
    /// - Throws: ``IntegrationError/malformedPayload(_:)`` se non è interpretabile.
    func parseReservation(_ payload: Data) throws -> ExternalReservation
}
