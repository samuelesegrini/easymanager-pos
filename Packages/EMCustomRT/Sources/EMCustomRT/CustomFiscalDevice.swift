public import EMFiscalIT
public import EMHardwareKit
public import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Un registratore telematico Custom con il Web Service XML attivo.
///
/// - Important: scritto da fonti pubbliche e provato contro risposte simulate,
///   **non** su una RT Custom vera.
public struct CustomFiscalDevice: FiscalDevice, CashDrawerDevice {
    struct Response: Sendable {
        var statusCode: Int
        var body: String
    }

    /// Come il driver manda un corpo XML e ne riceve la risposta.
    typealias Transport = @Sendable (URLRequest) async throws -> Response

    let host: String
    let serialNumber: String?
    let timeout: TimeInterval
    /// I codici di pagamento della RT.
    public let profile: FiscalDeviceProfile
    let transport: Transport

    /// Crea il driver di una RT Custom.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"`; con `https://`
    ///     davanti se la RT risponde solo cifrata.
    ///   - serialNumber: La matricola, undici caratteri stampati su ogni
    ///     scontrino. È anche l'accesso al Web Service, e senza non si fanno resi.
    ///   - timeout: Il timeout di rete in secondi.
    ///   - profile: I codici di pagamento.
    public init(
        host: String, serialNumber: String?, timeout: TimeInterval = 15,
        profile: FiscalDeviceProfile = .customXML
    ) {
        self.init(host: host, serialNumber: serialNumber, timeout: timeout, profile: profile,
                  transport: CustomHTTP.send)
    }

    init(host: String, serialNumber: String?, timeout: TimeInterval = 15,
         profile: FiscalDeviceProfile = .customXML, transport: @escaping Transport) {
        self.host = host
        self.serialNumber = serialNumber
        self.timeout = timeout
        self.profile = profile
        self.transport = transport
    }

    private var address: String { host.replacing(/^https?:\/\//, with: "") }

    /// Identificativo derivato dall'indirizzo.
    public var id: HardwareDeviceID { HardwareDeviceID("custom-fiscal-\(address)") }
    /// L'indirizzo, nella forma che la diagnostica sa mostrare.
    public var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: address) }

    /// Vendita, reso se si conosce la matricola, rapporti X e Z, dato del cliente
    /// e cassetto.
    public var capabilities: Set<HardwareCapability> {
        var known: Set<HardwareCapability> = [
            .fiscalSale, .fiscalDailyClose, .fiscalInterimReport, .fiscalCustomerData, .cashDrawer,
        ]
        if serialNumber != nil { known.insert(.fiscalRefund) }
        return known
    }

    /// Batte uno scontrino.
    /// - Returns: L'esito, con il numero nella forma `0042-0007`.
    /// - Throws: `HardwareIssue.rejected(code:message:)` se la RT rifiuta e il
    ///   documento non è uscito; un altro caso se non si sa.
    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        try await issue(CustomXML.receipt(receipt, profile: profile))
    }

    /// Emette un reso che richiama il documento originale.
    /// - Throws: `HardwareIssue.rejected(code:message:)` se manca la matricola o
    ///   la RT non trova l'originale.
    public func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        guard let serialNumber else {
            throw HardwareIssue.rejected(code: "custom-serial",
                                         message: "per i resi serve la matricola della RT")
        }
        return try await issue(CustomXML.refund(refund, serialNumber: serialNumber, profile: profile))
    }

    /// Esegue la chiusura giornaliera.
    public func dailyClose() async throws {
        // La RT stampa e trasmette prima di rispondere.
        try await send(CustomXML.zReport(operatorID: profile.operatorID), timeout: max(timeout, 45)).check()
    }

    /// Stampa il rapporto X, senza chiudere la giornata.
    public func interimReport() async throws {
        try await send(CustomXML.xReport(operatorID: profile.operatorID)).check()
    }

    /// Manda l'impulso al cassetto collegato alla RT.
    public func openDrawer() async throws {
        try await send(CustomXML.command("openDrawer")).check()
    }

    /// Interroga la RT senza stampare niente.
    public func status() async -> HardwareStatus {
        do {
            try await send(CustomXML.command("queryPrinterStatus")).check()
            return .ready
        } catch let issue as HardwareIssue {
            return .unavailable(issue)
        } catch {
            return .unavailable(.unknown(String(describing: error)))
        }
    }

    private func issue(_ xml: String) async throws -> FiscalOutcome {
        let reply = try await send(xml)
        // `receiptStep` diverso da zero è un documento rimasto aperto, anche
        // quando la RT dice di sì: va annullato, o blocca il prossimo.
        guard reply.isOpen == false else {
            let reset = try? await send(CustomXML.command("resetPrinter", [("operator", profile.operatorID)]))
            throw HardwareIssue.rejected(
                code: "custom-\(reply.status)",
                message: reset?.succeeded == true
                    ? "la RT Custom non ha chiuso il documento, che è stato annullato"
                    : "la RT Custom ha un documento aperto: annullalo dal registratore prima di riprovare"
            )
        }
        try reply.check()
        guard let close = reply.value("nClose"), let document = reply.value("fiscalDoc") else {
            throw HardwareIssue.malformedResponse("manca il numero del documento")
        }
        return FiscalOutcome(documentNumber: "\(close)-\(document)", zNumber: close, rawResponse: reply.body)
    }

    private func send(_ xml: String, timeout: TimeInterval? = nil) async throws -> CustomReply {
        let base = host.hasPrefix("http://") || host.hasPrefix("https://") ? host : "http://\(host)"
        guard let url = URL(string: "\(base)/xml/printer.htm"), url.host != nil else {
            throw HardwareIssue.misconfigured(endpoint: host)
        }
        var request = URLRequest(url: url, timeoutInterval: timeout ?? self.timeout)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let serialNumber {
            let credentials = Data("\(serialNumber):\(serialNumber)".utf8).base64EncodedString()
            request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = Data(xml.utf8)

        let response: Response
        do {
            response = try await transport(request)
        } catch let issue as HardwareIssue {
            throw issue
        } catch {
            throw HardwareIssue.notReachable(endpoint: host)
        }
        if response.statusCode == 401 || response.statusCode == 403 {
            throw HardwareIssue.rejected(code: "custom-access",
                                         message: "la RT non accetta la matricola: controlla che sia quella dello scontrino")
        }
        return try CustomReply(response.body)
    }
}

/// La risposta di una RT Custom.
struct CustomReply {
    let body: String
    let succeeded: Bool
    let status: String

    init(_ body: String) throws {
        guard let tag = body.firstMatch(of: /<response\b([^>]*)>/)?.1,
              let success = tag.firstMatch(of: /success\s*=\s*"([^"]*)"/)?.1 else {
            throw HardwareIssue.malformedResponse("la risposta non è quella di una RT Custom")
        }
        self.body = body
        succeeded = success == "true"
        status = tag.firstMatch(of: /status\s*=\s*"([^"]*)"/).map { String($0.1) } ?? "?"
    }

    /// `true` se la RT ha lasciato un documento a metà.
    var isOpen: Bool { value("receiptStep").flatMap(Int.init).map { $0 != 0 } ?? false }

    func check() throws {
        guard succeeded else {
            throw HardwareIssue.rejected(code: "custom-\(status)", message: "la RT Custom ha risposto errore \(status)")
        }
    }

    func value(_ name: String) -> String? {
        guard let open = body.range(of: "<\(name)>"),
              let close = body.range(of: "</\(name)>", range: open.upperBound..<body.endIndex) else { return nil }
        let text = body[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
