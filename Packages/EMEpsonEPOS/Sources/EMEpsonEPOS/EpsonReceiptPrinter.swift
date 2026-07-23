import Foundation
import EMHardwareKit

/// Una stampante termica Epson serie TM, pilotata via ePOS-Print su HTTP.
///
/// Implementazione concreta di `ReceiptPrinter` (in `EMHardwareKit`) per le
/// comande e i preconti. Rende ogni `PrintJob` nel dialetto ePOS-Print con
/// ``EPOSPrintXML`` e lo invia in POST all'endpoint della stampante; le risposte
/// passano da ``EPOSResponse`` che le traduce in `HardwareError`.
public struct EpsonReceiptPrinter: ReceiptPrinter {
    let host: String
    let timeout: TimeInterval

    /// Crea il driver per una stampante raggiungibile a un dato host.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"` (la porta serve ai test).
    ///   - timeout: Il timeout di rete in secondi; 10 di default.
    public init(host: String, timeout: TimeInterval = 10) {
        self.host = host
        self.timeout = timeout
    }

    var endpoint: URL? {
        URL(string: "http://\(host)/cgi-bin/epos/service.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")
    }

    /// Stampa una comanda o un preconto sulla stampante Epson.
    /// - Parameter job: Il documento da stampare.
    /// - Throws: Un `HardwareError` se la stampante non risponde
    ///   o rifiuta il documento (carta finita, coperchio aperto…).
    public func print(_ job: PrintJob) async throws {
        try await send(EPOSPrintXML.body(for: job))
    }

    /// Verifica che la stampante risponda, senza consumare carta.
    ///
    /// Invia un documento vuoto e senza taglio: la stampante conferma di essere
    /// raggiungibile senza far avanzare il rotolo.
    /// - Throws: Un `HardwareError` se il dispositivo non risponde.
    public func checkHealth() async throws {
        try await send(EPOSPrintXML.body(for: PrintJob(title: "", lines: [], cutAtEnd: false)))
    }

    private func send(_ xml: String) async throws {
        guard let endpoint else { throw HardwareError.misconfigured(host: host) }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\"", forHTTPHeaderField: "SOAPAction")
        request.httpBody = Data(xml.utf8)

        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw HardwareError.notReachable(host: host)
        }
        guard let body = String(data: data, encoding: .utf8) else {
            throw HardwareError.malformedResponse("risposta non testuale")
        }
        try EPOSResponse.check(body)
    }
}
