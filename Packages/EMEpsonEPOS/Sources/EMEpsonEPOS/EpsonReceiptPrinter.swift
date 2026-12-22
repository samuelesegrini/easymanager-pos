public import Foundation
public import EMHardwareKit
import EMFiscalIT
import EMMoney

/// Una stampante termica Epson serie TM, pilotata via ePOS-Print su HTTP.
///
/// Implementazione concreta di `PrintDevice` (in `EMHardwareKit`) per le
/// comande e i preconti. Rende ogni `PrintDocument` nel dialetto ePOS-Print con
/// ``EPOSPrintXML`` e lo invia in POST all'endpoint della stampante; le risposte
/// passano da ``EPOSResponse`` che le traduce in `HardwareIssue`.
public struct EpsonPrintDevice: PrintDevice, CashDrawerDevice {
    let host: String
    let timeout: TimeInterval

    /// Identificativo derivato dall'indirizzo, non dal nome del tipo.
    ///
    /// Il default del protocollo lo derivava da `String(describing: Self.self)`:
    /// due stampanti di due reparti rispondevano `"EpsonPrintDevice"` tutte e
    /// due. Con la corsia seriale per dispositivo quella collisione non sarebbe
    /// più una riga brutta in diagnostica — sarebbe la cucina in coda dietro il
    /// bar. L'host è ciò che distingue davvero due stampanti.
    public var id: HardwareDeviceID { HardwareDeviceID("epson-print-\(host)") }

    /// L'indirizzo, nella forma che la diagnostica sa mostrare.
    ///
    /// Prima qui c'era un `endpoint: URL?` interno che *non* soddisfaceva il
    /// requisito `endpoint: HardwareEndpoint?`: vinceva il default `nil`, e il
    /// pannello dispositivi non sapeva dire a quale indirizzo aveva parlato.
    public var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: host) }

    /// Crea il driver per una stampante raggiungibile a un dato host.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"` (la porta serve ai test).
    ///   - timeout: Il timeout di rete in secondi; 10 di default.
    public init(host: String, timeout: TimeInterval = 10) {
        self.host = host
        self.timeout = timeout
    }

    var serviceURL: URL? {
        URL(string: "http://\(host)/cgi-bin/epos/service.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")
    }

    /// Stampa una comanda o un preconto sulla stampante Epson.
    /// - Parameter job: Il documento da stampare.
    /// - Throws: Un `HardwareIssue` se la stampante non risponde
    ///   o rifiuta il documento (carta finita, coperchio aperto…).
    public func print(_ job: PrintDocument) async throws {
        try await send(EPOSPrintXML.body(for: job))
    }

    /// Stampa, e apre il cassetto se ce n'è uno collegato.
    public var capabilities: Set<HardwareCapability> { [.printDocument, .cashDrawer] }

    /// Manda l'impulso al cassetto collegato alla stampante.
    /// - Throws: Un `HardwareIssue` se la stampante non risponde.
    public func openDrawer() async throws {
        try await send(EPOSPrintXML.openDrawer())
    }

    /// Interroga la stampante, senza consumare carta.
    ///
    /// Invia un documento vuoto e senza taglio: la stampante conferma di essere
    /// raggiungibile senza far avanzare il rotolo.
    ///
    /// Prima questo metodo si chiamava `checkHealth()` e **non veniva mai
    /// eseguito**: `checkHealth()` viveva solo in una `extension` di
    /// `HardwareDevice`, quindi attraverso `any PrintDevice` — che è come l'hub
    /// tiene i driver — si dispatchava staticamente al default dell'estensione.
    /// Il pannello dispositivi ha riportato «Pronto» per ogni stampante del
    /// locale, sempre, senza mandare un pacchetto. `status()` è un requisito del
    /// protocollo: si dispatcha dinamicamente, e questo codice gira davvero.
    ///
    /// - Returns: `.ready` se la stampante risponde, altrimenti
    ///   `.unavailable` con l'issue che il driver ha saputo riconoscere.
    public func status() async -> HardwareStatus {
        do {
            try await send(EPOSPrintXML.body(for: PrintDocument(title: "", lines: [], cutAtEnd: false)))
            return .ready
        } catch let issue as HardwareIssue {
            // Carta finita e coperchio aperto sono condizioni da mostrare, non
            // ragioni per dire che il dispositivo non c'è: la stampante ha
            // risposto, e ha risposto che le manca qualcosa.
            switch issue {
            case .paperOut, .coverOpen, .busy:
                return .degraded(issue)
            default:
                return .unavailable(issue)
            }
        } catch {
            return .unavailable(.unknown(error.localizedDescription))
        }
    }

    private func send(_ xml: String) async throws {
        guard let serviceURL else { throw HardwareIssue.misconfigured(endpoint: host) }
        var request = URLRequest(url: serviceURL)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\"", forHTTPHeaderField: "SOAPAction")
        request.httpBody = Data(xml.utf8)

        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw HardwareIssue.notReachable(endpoint: host)
        }
        guard let body = String(data: data, encoding: .utf8) else {
            throw HardwareIssue.malformedResponse("risposta non testuale")
        }
        try EPOSResponse.check(body)
    }
}
