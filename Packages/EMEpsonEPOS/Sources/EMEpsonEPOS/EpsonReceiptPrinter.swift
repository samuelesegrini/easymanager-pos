import Foundation
import EMHardwareKit

/// Stampante termica Epson serie TM, pilotata via ePOS-Print su HTTP.
/// `host` è "ip" oppure "ip:porta" (la porta serve ai test).
public struct EpsonReceiptPrinter: ReceiptPrinter {
    let host: String
    let timeout: TimeInterval

    public init(host: String, timeout: TimeInterval = 10) {
        self.host = host
        self.timeout = timeout
    }

    var endpoint: URL? {
        URL(string: "http://\(host)/cgi-bin/epos/service.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")
    }

    public func print(_ job: PrintJob) async throws {
        try await send(EPOSPrintXML.body(for: job))
    }

    /// Documento vuoto senza taglio: la stampante risponde senza consumare carta.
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
