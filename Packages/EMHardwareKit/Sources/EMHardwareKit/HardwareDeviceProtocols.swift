public import EMMoney
import Foundation

/// Informazioni comuni esposte da ogni driver hardware.
///
/// I conformer devono essere `Sendable` per poter attraversare actor e task group.
/// Non usare `@MainActor` qui: se un driver deve parlare con framework UI, isola
/// quell'adapter concreto e non l'intero contratto hardware.
///
/// ## Perché ``id`` e ``status()`` non hanno un default
///
/// Li avevano. ``id`` derivava dal nome del tipo, quindi due stampanti della
/// stessa marca in due reparti diversi rispondevano lo stesso identificativo;
/// ``status()`` rispondeva `.ready` a chiunque non la implementasse, e siccome
/// i driver veri non la implementavano, la diagnostica dell'app ha riportato
/// «Pronto» per ogni stampante del locale senza mai mandare un pacchetto.
///
/// Un default su un'osservazione è una risposta inventata. Su una dichiarazione
/// — ``role``, ``capabilities`` — il default va bene, perché il driver la
/// dichiarazione la fa comunque.
public protocol HardwareDevice: Sendable {
    /// Identificativo stabile del dispositivo, distinto per **istanza**.
    ///
    /// Due stampanti dello stesso modello in due reparti sono due dispositivi:
    /// devono avere due identificativi, perché è su questo che l'hub serializza
    /// i comandi e la diagnostica distingue le righe.
    var id: HardwareDeviceID { get }
    /// Ruolo principale nel flusso operativo.
    var role: HardwareRole { get }
    /// Endpoint fisico o logico, se utile alla diagnostica.
    var endpoint: HardwareEndpoint? { get }
    /// Capability supportate dal dispositivo.
    var capabilities: Set<HardwareCapability> { get }
    /// Stato corrente osservato, interrogando il dispositivo.
    ///
    /// Non ha default: un driver che non sa rispondere deve dirlo con
    /// ``HardwareStatus/unavailable(_:)``, non tacere e farsi dare per pronto.
    /// Può costare un giro di rete; l'hub la chiama con cache — vedi
    /// ``HardwareHub/status(of:refreshing:)``.
    func status() async -> HardwareStatus
}

public extension HardwareDevice {
    /// Default per dispositivi senza endpoint fisico, come mock o adapter software.
    var endpoint: HardwareEndpoint? { nil }
}

/// Dispositivo capace di stampare documenti non fiscali, come comande e preconti.
public protocol PrintDevice: HardwareDevice {
    /// Stampa un documento non fiscale.
    func print(_ document: PrintDocument) async throws
}

public extension PrintDevice {
    /// Ruolo standard per dispositivi di stampa produzione.
    var role: HardwareRole { .productionPrint }
    /// Capability standard per dispositivi di stampa produzione.
    var capabilities: Set<HardwareCapability> { [.printDocument] }
}

/// Dispositivo di pagamento elettronico.
public protocol PaymentDevice: HardwareDevice {
    /// Richiede un pagamento elettronico.
    ///
    /// - Throws: Un ``HardwareIssue`` **solo** se l'importo non è mai arrivato al
    ///   terminale: chi chiama è autorizzato a riprovare. Se l'importo è partito
    ///   e la risposta si è persa si restituisce
    ///   ``PaymentOutcome/uncertain(reason:)``, mai un errore.
    func pay(_ amount: Money) async throws -> PaymentOutcome
}

/// Un terminale che sa dire com'è finita la sua ultima operazione.
///
/// È ciò che serve quando la risposta a un pagamento si è persa per strada.
public protocol PaymentInquiryDevice: PaymentDevice {
    /// L'ultima operazione conclusa, `nil` se il terminale non ne ricorda.
    func lastPayment() async throws -> PaymentRecord?
}

/// Un dispositivo a cui è collegato il cassetto dei contanti.
///
/// Il cassetto non ha una rete sua: lo apre l'impulso di una stampante o della
/// RT. Per questo non è un ruolo, ma una cosa in più che un dispositivo sa fare.
public protocol CashDrawerDevice: HardwareDevice {
    /// Manda l'impulso di apertura.
    ///
    /// Un successo dice che l'impulso è partito, non che il cassetto si è
    /// aperto: nessun dispositivo sa se c'è un cassetto dall'altra parte.
    func openDrawer() async throws
}

public extension PaymentDevice {
    /// Ruolo standard per terminali di pagamento.
    var role: HardwareRole { .payment }
    /// Capability standard per terminali di pagamento.
    var capabilities: Set<HardwareCapability> { [.electronicPayment] }
}

/// Dispositivo o sorgente software che produce codici barcode/QR.
public protocol ScanDevice: HardwareDevice {
    /// Apre una sessione di scansione e ne restituisce i codici.
    ///
    /// È un **metodo**, non una proprietà: chiamarlo ha un effetto — accende la
    /// fotocamera, apre la porta del lettore — e una proprietà calcolata che
    /// accende una fotocamera è una trappola. Da proprietà lo era davvero:
    /// `CameraScanDevice` teneva una sola continuation e il secondo accesso
    /// sovrascriveva il primo, uccidendo in silenzio chi stava già leggendo.
    ///
    /// - Returns: I codici della sessione. Il flusso è a **consumatore singolo**:
    ///   chi ne apre due ottiene due sessioni indipendenti, e sta a lui sapere
    ///   se il dispositivo sottostante le regge.
    func scan() -> AsyncStream<String>
}

public extension ScanDevice {
    /// Ruolo standard per scanner barcode/QR.
    var role: HardwareRole { .scan }
    /// Capability standard per scanner barcode/QR.
    var capabilities: Set<HardwareCapability> { [.barcodeScan] }
}

/// Display rivolto al cliente, per mostrare il conto mentre si compone.
///
/// Esisteva ``HardwareRole/customerDisplay``, esisteva
/// ``HardwareCapability/customerDisplay``, esisteva il requisito di readiness —
/// e non esisteva un contratto per pilotarne uno. Un ruolo senza protocollo è
/// una casella che la readiness può solo dichiarare mancante.
public protocol CustomerDisplayDevice: HardwareDevice {
    /// Mostra una riga di cortesia con il totale corrente.
    ///
    /// - Parameters:
    ///   - text: Testo da mostrare, già localizzato dal chiamante.
    ///   - total: Totale da affiancare al testo, se il momento ne ha uno.
    func display(_ text: String, total: Money?) async throws
    /// Riporta il display allo stato di riposo.
    func clear() async throws
}

public extension CustomerDisplayDevice {
    /// Ruolo standard per i display cliente.
    var role: HardwareRole { .customerDisplay }
    /// Capability standard per i display cliente.
    var capabilities: Set<HardwareCapability> { [.customerDisplay] }
}
