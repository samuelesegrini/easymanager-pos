public import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
public import EMHardwareKit
public import EMFiscalIT

/// Un registratore telematico RCH (Print!F, Onda RT), via il web server della RT.
///
/// È il secondo driver fiscale, ed esiste soprattutto per provare che
/// `FiscalDevice` regge una marca che non parla XML Epson: comandi a stringa,
/// codici di pagamento diversi, niente reso né rapporto X nel protocollo
/// pubblico. Dove il protocollo non è documentato il driver **rifiuta**, e lo
/// dichiara nelle capability, invece di inventare comandi da mandare a un
/// dispositivo fiscale.
///
/// - Important: non provato su una RT RCH vera. Vedi ``RCHCommands``.
public struct RCHFiscalDevice: FiscalDevice {
    /// Come il driver manda un corpo XML e ne riceve la risposta.
    typealias Transport = @Sendable (_ url: URL, _ body: String, _ timeout: TimeInterval) async throws -> String

    let host: String
    let timeout: TimeInterval
    /// I codici di pagamento della RT.
    public let profile: FiscalDeviceProfile
    let transport: Transport

    /// Identificativo derivato dall'indirizzo.
    public var id: HardwareDeviceID { HardwareDeviceID("rch-fiscal-\(host)") }

    /// L'indirizzo, nella forma che la diagnostica sa mostrare.
    public var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: host) }

    /// Vendita e chiusura giornaliera: reso, rapporto X ed esito di
    /// trasmissione non sono nel protocollo pubblico.
    public var capabilities: Set<HardwareCapability> {
        [.fiscalSale, .fiscalDailyClose]
    }

    /// Crea il driver per una RT RCH raggiungibile a un dato host.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"`.
    ///   - timeout: Il timeout di rete in secondi; 15 di default.
    ///   - profile: I codici di pagamento; quelli RCH di default.
    public init(host: String, timeout: TimeInterval = 15, profile: FiscalDeviceProfile = .rchPrintF) {
        self.init(host: host, timeout: timeout, profile: profile, transport: Self.httpPost)
    }

    init(host: String, timeout: TimeInterval, profile: FiscalDeviceProfile, transport: @escaping Transport) {
        self.host = host
        self.timeout = timeout
        self.profile = profile
        self.transport = transport
    }

    var serviceURL: URL? {
        URL(string: "http://\(host)/service.cgi")
    }

    /// Batte uno scontrino.
    ///
    /// La risposta della RT porta l'ultima chiusura e l'ultimo documento, ma non
    /// dice se il documento è quello appena chiesto. Si legge il contatore prima
    /// e dopo: il numero si dà solo se è avanzato di uno. Altrimenti resta vuoto,
    /// e si legge sullo scontrino: un numero sbagliato farebbe richiamare a un
    /// reso il documento di un altro cliente.
    /// - Parameter receipt: Le righe e i pagamenti del documento.
    /// - Returns: L'esito, con il numero nella forma `0042-0007` se si conosce.
    /// - Throws: `HardwareIssue` se il documento non è battibile su RCH, se la
    ///   RT è occupata, lo rifiuta o non risponde.
    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        let commands = try RCHCommands.receipt(receipt, profile: profile)
        let before = Counter(try await send([]))
        let body = try await send(commands)
        var after = Counter(body)
        if let before, after == before {
            after = (try? await send([])).flatMap(Counter.init)
        }
        guard let before, let after, after.close == before.close, after.document == before.document + 1 else {
            return FiscalOutcome(documentNumber: "", transmission: .sconosciuto,
                                 transmissionDetail: "numero documento non riportato dalla RT RCH",
                                 rawResponse: body)
        }
        return FiscalOutcome(documentNumber: after.documentNumber, zNumber: String(after.close + 1), rawResponse: body)
    }

    /// I contatori della RT: l'ultima chiusura fatta e l'ultimo documento emesso.
    struct Counter: Equatable {
        var close: Int
        var document: Int

        init?(_ xml: String) {
            guard let close = RCHFiscalDevice.value("lastZ", in: xml).flatMap(Int.init),
                  let document = RCHFiscalDevice.value("lastDocF", in: xml).flatMap(Int.init) else { return nil }
            self.close = close
            self.document = document
        }

        /// Il documento appartiene alla giornata che si chiuderà con la prossima.
        var documentNumber: String {
            [close + 1, document].map { String(repeating: "0", count: max(0, 4 - "\($0)".count)) + "\($0)" }
                .joined(separator: "-")
        }
    }

    /// Esegue la chiusura giornaliera, che invia anche i corrispettivi.
    /// - Throws: `HardwareIssue` se la RT è occupata, rifiuta o non risponde.
    public func dailyClose() async throws {
        _ = try await send(RCHCommands.dailyClose())
    }

    /// Interroga la RT senza emettere niente: una richiesta vuota.
    /// - Returns: `.ready` se la RT risponde con `errorCode` 0.
    public func status() async -> HardwareStatus {
        do {
            _ = try await send([])
            return .ready
        } catch let issue as HardwareIssue {
            if case .busy = issue { return .degraded(issue) }
            return .unavailable(issue)
        } catch {
            return .unavailable(.unknown(error.localizedDescription))
        }
    }

    private func send(_ commands: [String]) async throws -> String {
        guard let serviceURL else { throw HardwareIssue.misconfigured(endpoint: host) }
        let body: String
        do {
            body = try await transport(serviceURL, RCHCommands.xml(commands), timeout)
        } catch let issue as HardwareIssue {
            throw issue
        } catch {
            throw HardwareIssue.notReachable(endpoint: host)
        }
        try Self.check(body)
        return body
    }

    /// Legge la risposta: `errorCode` 0 è eseguito, `busy` 1 è RT occupata
    /// (la richiesta va ripetuta), un `errorCode` mancante è una risposta che
    /// non si sa leggere.
    ///
    /// Statica per essere provabile senza una RT.
    static func check(_ xml: String) throws {
        guard let codice = value("errorCode", in: xml) else {
            throw HardwareIssue.malformedResponse("manca errorCode")
        }
        if value("busy", in: xml) == "1" {
            throw HardwareIssue.busy
        }
        guard codice == "0" else {
            throw HardwareIssue.rejected(code: "rch-\(codice)", message: "la RT RCH ha risposto errore \(codice)")
        }
    }

    static func value(_ name: String, in xml: String) -> String? {
        guard let open = xml.range(of: "<\(name)>"),
              let close = xml.range(of: "</\(name)>", range: open.upperBound..<xml.endIndex)
        else { return nil }
        return String(xml[open.upperBound..<close.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let httpPost: Transport = { url, body, timeout in
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let text = String(data: data, encoding: .utf8) else {
            throw HardwareIssue.malformedResponse("risposta non testuale")
        }
        return text
    }
}
