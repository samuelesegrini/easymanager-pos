import Foundation
import EMHardwareKit

/// Un registratore telematico Epson (FP-81 II RT e simili), via Fiscal ePOS-Print.
///
/// Implementazione concreta di `FiscalRegister` (in `EMHardwareKit`). Serializza
/// il `FiscalReceipt` in XML con ``FiscalXML``, lo invia
/// all'endpoint `fpmate.cgi` del dispositivo e ne legge il numero di documento;
/// se manca, solleva un errore invece di dare per buono uno scontrino fantasma.
public struct EpsonFiscalRegister: FiscalRegister {
    let host: String
    let timeout: TimeInterval

    /// Crea il driver per un registratore telematico raggiungibile a un dato host.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"`.
    ///   - timeout: Il timeout di rete in secondi; 15 di default, la RT è più lenta.
    public init(host: String, timeout: TimeInterval = 15) {
        self.host = host
        self.timeout = timeout
    }

    var endpoint: URL? {
        URL(string: "http://\(host)/cgi-bin/fpmate.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")
    }

    /// Batte uno scontrino fiscale sul registratore telematico.
    /// - Parameter receipt: Le righe e i pagamenti del documento commerciale.
    /// - Returns: L'esito con il numero di documento (e il numero Z, se presente).
    /// - Throws: Un `HardwareError` (di `EMHardwareKit`): `malformedResponse` se
    ///   la RT non riporta il numero di documento, un altro caso se rifiuta o
    ///   non risponde.
    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.receipt(receipt))
        // Senza numero di documento l'incasso non e' tracciabile: meglio un
        // errore in cassa che uno scontrino fantasma dato per buono.
        guard let number = element("fiscalReceiptNumber", in: body) else {
            throw HardwareError.malformedResponse("manca fiscalReceiptNumber")
        }
        return FiscalOutcome(documentNumber: number, zNumber: element("zRepNumber", in: body))
    }

    /// Esegue la chiusura giornaliera stampando il rapporto Z.
    /// - Throws: Un `HardwareError` se la chiusura non va a buon fine.
    public func dailyClose() async throws {
        _ = try await send(FiscalXML.zReport())
    }

    /// Verifica che la RT risponda, senza emettere alcun documento.
    /// - Throws: Un `HardwareError` se il dispositivo non risponde.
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
