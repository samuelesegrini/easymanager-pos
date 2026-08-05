import Foundation

/// Un guasto o un rifiuto proveniente da un dispositivo, con un messaggio pronto per la sala.
///
/// Ogni driver di ``EMHardwareKit`` traduce i propri fallimenti in uno di questi
/// casi: la sala non deve mai vedere un errore muto o un codice grezzo. La
/// proprietà ``displayMessage`` fornisce per ciascun caso una frase mostrabile
/// all'operatore.
public enum HardwareError: Error, Sendable, Equatable {
    /// Il dispositivo non risponde: spento, scollegato o irraggiungibile in rete.
    case notReachable(host: String)
    /// Indirizzo non utilizzabile: è un errore di anagrafica in `devices`, non
    /// un guasto. Distinto da `notReachable` perché manda a controllare la
    /// riga sbagliata invece che cavi e rete.
    case misconfigured(host: String)
    /// Carta esaurita nel rotolo.
    case paperOut
    /// Coperchio della stampante aperto.
    case coverOpen
    /// Dispositivo occupato da un'altra operazione: riprovare tra poco.
    case deviceBusy
    /// Il dispositivo ha rifiutato il documento, riportando un codice e un
    /// messaggio propri del protocollo.
    case rejected(code: String, message: String)
    /// La risposta del dispositivo non è nel formato atteso e non è interpretabile.
    case malformedResponse(String)

    /// Il messaggio da mostrare all'operatore per questo errore, nella lingua
    /// del dispositivo (italiano e inglese; vedi `Localizable.xcstrings`).
    ///
    /// Il testo va cercato nel bundle del pacchetto (`.module`): `Bundle.main` è
    /// quello dell'app e qui restituirebbe la chiave grezza.
    public var displayMessage: String {
        switch self {
        case .notReachable(let host):
            String(localized: "Dispositivo non raggiungibile (\(host))", bundle: .module)
        case .misconfigured(let host):
            String(localized: "Indirizzo dispositivo non valido (\(host)): correggilo in Dispositivi", bundle: .module)
        case .paperOut:
            String(localized: "Carta finita", bundle: .module)
        case .coverOpen:
            String(localized: "Coperchio aperto", bundle: .module)
        case .deviceBusy:
            String(localized: "Dispositivo occupato", bundle: .module)
        case .rejected(let code, let message):
            String(localized: "Rifiutato dal dispositivo [\(code)]: \(message)", bundle: .module)
        case .malformedResponse(let detail):
            String(localized: "Risposta non comprensibile: \(detail)", bundle: .module)
        }
    }
}

/// Una stampante termica non fiscale, per comande e preconti.
///
/// È l'astrazione che ``HardwareRegistry`` indirizza per reparto. Un driver
/// concreto — per esempio `EpsonReceiptPrinter`, nel pacchetto `EMEpsonEPOS` —
/// riceve un ``PrintJob`` e lo rende nel dialetto della propria marca.
public protocol ReceiptPrinter: Sendable {
    /// Stampa un documento.
    /// - Parameter job: Il contenuto da stampare, indipendente dalla marca.
    /// - Throws: Un ``HardwareError`` se la stampa non va a buon fine.
    func print(_ job: PrintJob) async throws
    /// Verifica raggiungibilità e stato del dispositivo, per il pannello admin.
    /// - Throws: Un ``HardwareError`` se il dispositivo non risponde o segnala un problema.
    func checkHealth() async throws
}

/// Un registratore telematico (RT), per scontrini fiscali e chiusura giornaliera.
///
/// Distinto da ``ReceiptPrinter`` perché emette documenti commerciali validi ai
/// fini fiscali e tiene la memoria di riepilogo. Il driver Epson concreto è
/// `EpsonFiscalRegister`, nel pacchetto `EMEpsonEPOS`.
public protocol FiscalRegister: Sendable {
    /// Batte uno scontrino fiscale.
    /// - Parameter receipt: Le righe e i pagamenti del documento commerciale.
    /// - Returns: L'esito con il numero di documento assegnato dalla RT.
    /// - Throws: Un ``HardwareError`` se la RT rifiuta o non risponde.
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome
    /// Esegue la chiusura giornaliera (rapporto Z).
    /// - Throws: Un ``HardwareError`` se la chiusura non va a buon fine.
    func dailyClose() async throws
    /// Verifica raggiungibilità e stato del dispositivo, per il pannello admin.
    /// - Throws: Un ``HardwareError`` se il dispositivo non risponde o segnala un problema.
    func checkHealth() async throws
    /// Chiede al dispositivo com'è andata l'ultima trasmissione telematica dei
    /// corrispettivi all'Agenzia delle Entrate.
    /// - Returns: Un ``FiscalOutcome`` il cui ``FiscalOutcome/transmission``
    ///   porta l'esito; il numero di documento qui non è significativo.
    /// - Throws: Un ``HardwareError`` se il dispositivo non risponde o rifiuta.
    func transmissionReport() async throws -> FiscalOutcome
    /// Emette un documento di reso che rettifica un documento precedente.
    /// - Parameter refund: Le righe rese e il riferimento all'originale.
    /// - Returns: L'esito con il numero del documento di reso.
    /// - Throws: Un ``HardwareError`` se la RT rifiuta o non risponde.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome
}

public extension FiscalRegister {
    /// Un driver che non sa emettere resi lo dice.
    ///
    /// Non restituisce un esito finto: chi lo chiama deve poter mostrare
    /// all'operatore perché il reso non si può fare, invece di registrarne uno
    /// che non è mai stato stampato.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        throw HardwareError.rejected(code: "no-refund",
                                     message: "questo dispositivo non emette resi")
    }

    /// Un driver che non sa interrogare la trasmissione risponde `sconosciuto`.
    ///
    /// Mai `ok`: la differenza fra «non lo so» e «è andata bene» è tutta la
    /// ragione per cui questo metodo esiste. Il default esiste perché un driver
    /// muto non debba né mentire né smettere di compilare.
    func transmissionReport() async throws -> FiscalOutcome {
        FiscalOutcome(documentNumber: "", transmission: .sconosciuto)
    }
}

/// Un terminale di pagamento (POS): riceve l'importo e restituisce l'esito.
public protocol PaymentTerminal: Sendable {
    /// Richiede il pagamento di un importo al terminale.
    /// - Parameter amount: L'importo da incassare.
    /// - Returns: L'esito della transazione: approvata, rifiutata o annullata.
    /// - Throws: Un ``HardwareError`` se il terminale non è raggiungibile.
    func pay(_ amount: Money) async throws -> PaymentOutcome
}

/// Una sorgente di codici a barre / QR (la fotocamera oggi, lettori fisici domani).
public protocol BarcodeSource: Sendable {
    /// Il flusso dei codici letti, uno per scansione.
    var codes: AsyncStream<String> { get }
}
