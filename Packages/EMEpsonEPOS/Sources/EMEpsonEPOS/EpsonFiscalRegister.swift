import Foundation
import EMHardwareKit

/// Registratore telematico Epson (FP-81 II RT e simili) via Fiscal ePOS-Print.
public struct EpsonFiscalRegister: FiscalRegister {
    let host: String
    let timeout: TimeInterval

    public init(host: String, timeout: TimeInterval = 15) {
        self.host = host
        self.timeout = timeout
    }

    var endpoint: URL? {
        URL(string: "http://\(host)/cgi-bin/fpmate.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")
    }

    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.receipt(receipt))
        // Senza numero di documento l'incasso non e' tracciabile: meglio un
        // errore in cassa che uno scontrino fantasma dato per buono.
        guard let number = element("fiscalReceiptNumber", in: body) else {
            throw HardwareError.malformedResponse("manca fiscalReceiptNumber")
        }
        return FiscalOutcome(documentNumber: number, zNumber: element("zRepNumber", in: body))
    }

    public func dailyClose() async throws {
        _ = try await send(FiscalXML.zReport())
    }

    public func checkHealth() async throws {
        _ = try await send("""
        <?xml version="1.0" encoding="utf-8"?>
        <Service><printerFiscalReceipt><displayText operator="1" data="" /></printerFiscalReceipt></Service>
        """)
    }

    @discardableResult
    private func send(_ xml: String) async throws -> String {
        guard let endpoint else { throw HardwareError.misconfigured(host: host) }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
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
        return body
    }

    private func element(_ name: String, in xml: String) -> String? {
        guard let open = xml.range(of: "<\(name)>"),
              let close = xml.range(of: "</\(name)>", range: open.upperBound..<xml.endIndex)
        else { return nil }
        return String(xml[open.upperBound..<close.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
