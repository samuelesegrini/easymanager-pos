import Foundation

/// Stato operativo normalizzato di un dispositivo.
public enum HardwareStatus: Sendable, Equatable {
    /// Il dispositivo risponde ed e' pronto per l'operazione principale.
    case ready
    /// Il dispositivo risponde, ma segnala una condizione da mostrare o monitorare.
    case degraded(HardwareIssue)
    /// Il dispositivo non puo' eseguire l'operazione richiesta.
    case unavailable(HardwareIssue)
}

/// Un problema hardware pronto sia per UI operativa sia per log diagnostici.
///
/// I driver devono mappare qui errori di rete, codici proprietari e risposte non
/// interpretabili. La UI mostra ``displayMessage``; il codice applicativo conserva
/// il caso tipizzato per retry, escalation e diagnostica.
public enum HardwareIssue: Error, Sendable, Equatable {
    /// Il dispositivo non risponde all'endpoint configurato.
    case notReachable(endpoint: String)
    /// L'endpoint configurato non e' valido per il driver.
    case misconfigured(endpoint: String)
    /// Carta esaurita nel rotolo.
    case paperOut
    /// Coperchio o sportello del dispositivo aperto.
    case coverOpen
    /// Dispositivo occupato da un'altra operazione.
    case busy
    /// Il dispositivo ha rifiutato il comando con codice e messaggio propri.
    case rejected(code: String, message: String)
    /// La risposta e' arrivata, ma non e' nel formato atteso.
    case malformedResponse(String)
    /// Il dispositivo non supporta la capability richiesta.
    case unsupportedCapability(HardwareCapability)
    /// Nessun dispositivo configurato per ruolo e chiave richiesti.
    case missingDevice(role: HardwareRole, key: String?)
    /// L'identificativo richiesto non risulta registrato nell'hub.
    case deviceNotRegistered(HardwareDeviceID)
    /// Due dispositivi diversi dichiarano lo stesso ``HardwareDeviceID``.
    ///
    /// Non è pedanteria: l'hub serializza i comandi **per identificativo**, e due
    /// stampanti che si chiamano allo stesso modo finirebbero per aspettarsi a
    /// vicenda — la cucina in coda dietro il bar. Meglio un errore a
    /// composizione, dove c'è ancora qualcuno che può correggere la
    /// configurazione.
    case duplicateDeviceID(HardwareDeviceID)
    /// Errore non classificato ma mostrabile.
    case unknown(String)

    /// Messaggio breve per operatore e pannelli admin.
    public var displayMessage: String {
        switch self {
        case .notReachable(let endpoint):
            String(localized: "Dispositivo non raggiungibile (\(endpoint))", bundle: .module)
        case .misconfigured(let endpoint):
            String(localized: "Indirizzo dispositivo non valido (\(endpoint)): correggilo in Dispositivi", bundle: .module)
        case .paperOut:
            String(localized: "Carta finita", bundle: .module)
        case .coverOpen:
            String(localized: "Coperchio aperto", bundle: .module)
        case .busy:
            String(localized: "Dispositivo occupato", bundle: .module)
        case .rejected(let code, let message):
            String(localized: "Rifiutato dal dispositivo [\(code)]: \(message)", bundle: .module)
        case .malformedResponse(let detail):
            String(localized: "Risposta non comprensibile: \(detail)", bundle: .module)
        case .unsupportedCapability(let capability):
            String(localized: "Funzione hardware non supportata: \(capability.rawValue)", bundle: .module)
        case .missingDevice(let role, let key):
            if let key {
                String(localized: "Nessun dispositivo configurato per \(role.rawValue) (\(key))", bundle: .module)
            } else {
                String(localized: "Nessun dispositivo configurato per \(role.rawValue)", bundle: .module)
            }
        case .deviceNotRegistered(let id):
            String(localized: "Dispositivo non registrato: \(id.rawValue)", bundle: .module)
        case .duplicateDeviceID(let id):
            String(localized: "Due dispositivi dichiarano lo stesso identificativo: \(id.rawValue)", bundle: .module)
        case .unknown(let detail):
            detail
        }
    }
}
