public import Foundation
public import EMHardwareKit
public import EMFiscalIT
import EMMoney

/// Un registratore telematico Epson (FP-81 II RT e simili), via Fiscal ePOS-Print.
///
/// Implementazione concreta di `FiscalDevice` (in `EMHardwareKit`). Serializza
/// il `FiscalReceipt` in XML con ``FiscalXML``, lo invia
/// all'endpoint `fpmate.cgi` del dispositivo e ne legge il numero di documento;
/// se manca, solleva un errore invece di dare per buono uno scontrino fantasma.
public struct EpsonFiscalDevice: FiscalDevice, CashDrawerDevice {
    let host: String
    let timeout: TimeInterval
    /// Codici di pagamento, operatore e testi dei richiami.
    public let profile: FiscalDeviceProfile

    /// Identificativo derivato dall'indirizzo, non dal nome del tipo.
    public var id: HardwareDeviceID { HardwareDeviceID("epson-fiscal-\(host)") }

    /// L'indirizzo, nella forma che la diagnostica sa mostrare.
    public var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: host) }

    /// Crea il driver per un registratore telematico raggiungibile a un dato host.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"`.
    ///   - timeout: Il timeout di rete in secondi; 15 di default, la RT è più lenta.
    ///   - profile: Il dialetto della RT; quello delle FP di default.
    public init(host: String, timeout: TimeInterval = 15, profile: FiscalDeviceProfile = .epsonFP) {
        self.host = host
        self.timeout = timeout
        self.profile = profile
    }

    /// Il contratto fiscale completo, rapporto X compreso.
    public var capabilities: Set<HardwareCapability> {
        [.fiscalSale, .fiscalRefund, .fiscalDailyClose, .fiscalTransmissionReport, .fiscalInterimReport,
         .fiscalCustomerData, .cashDrawer]
    }

    var serviceURL: URL? {
        URL(string: "http://\(host)/cgi-bin/fpmate.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")
    }

    /// Batte uno scontrino fiscale sul registratore telematico.
    /// - Parameter receipt: Le righe e i pagamenti del documento commerciale.
    /// - Returns: L'esito con il numero di documento (e il numero Z, se presente).
    /// - Throws: Un `HardwareIssue` (di `EMHardwareKit`): `malformedResponse` se
    ///   la RT non riporta il numero di documento, un altro caso se rifiuta o
    ///   non risponde.
    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.receipt(receipt, profile: profile))
        // Senza numero di documento l'incasso non e' tracciabile: meglio un
        // errore in cassa che uno scontrino fantasma dato per buono.
        guard let number = element("fiscalReceiptNumber", in: body) else {
            throw HardwareIssue.malformedResponse("manca fiscalReceiptNumber")
        }
        return FiscalOutcome(documentNumber: number, zNumber: element("zRepNumber", in: body))
    }

    /// Esegue la chiusura giornaliera stampando il rapporto Z.
    /// - Throws: Un `HardwareIssue` se la chiusura non va a buon fine.
    public func dailyClose() async throws {
        _ = try await send(FiscalXML.zReport(operatorID: profile.operatorID))
    }

    /// Stampa il rapporto X, senza chiudere la giornata.
    /// - Throws: Un `HardwareIssue` se la RT rifiuta o non risponde.
    public func interimReport() async throws {
        _ = try await send(FiscalXML.xReport(operatorID: profile.operatorID))
    }

    /// Manda l'impulso al cassetto collegato alla RT.
    /// - Throws: Un `HardwareIssue` se la RT rifiuta — per esempio con un
    ///   documento aperto — o non risponde.
    public func openDrawer() async throws {
        _ = try await send(FiscalXML.openDrawer(operatorID: profile.operatorID))
    }

    /// Interroga la RT senza emettere alcun documento.
    ///
    /// Era `checkHealth()`, e come nella stampante non veniva mai eseguito:
    /// attraverso `any FiscalDevice` si dispatchava al default dell'estensione,
    /// che rispondeva sempre `.ready`. La cassa poteva dichiararsi pronta a
    /// incassare su una RT spenta.
    ///
    /// - Returns: `.ready` se la RT risponde, altrimenti `.unavailable`.
    public func status() async -> HardwareStatus {
        do {
            _ = try await send("""
            <?xml version="1.0" encoding="utf-8"?>
            <Service><printerFiscalReceipt><displayText operator="1" data="" /></printerFiscalReceipt></Service>
            """)
            return .ready
        } catch let issue as HardwareIssue {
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

    /// Emette un documento di reso sul registratore telematico.
    /// - Parameter refund: Le righe rese e il riferimento all'originale.
    /// - Returns: L'esito con il numero del documento di reso.
    /// - Throws: Un `HardwareIssue`: `malformedResponse` se la RT non riporta il
    ///   numero — un reso senza numero non è tracciabile, esattamente come uno
    ///   scontrino — un altro caso se rifiuta o non risponde.
    public func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.refund(refund, profile: profile))
        guard let number = element("fiscalReceiptNumber", in: body) else {
            throw HardwareIssue.malformedResponse("manca fiscalReceiptNumber")
        }
        let (esito, dettaglio) = Self.transmission(from: body)
        return FiscalOutcome(documentNumber: number, zNumber: element("zRepNumber", in: body),
                             transmission: esito, transmissionDetail: dettaglio,
                             transmissionDate: Self.transmissionDate(from: body),
                             rawResponse: body)
    }

    /// Chiede alla RT l'esito dell'ultima trasmissione telematica.
    /// - Returns: Un `FiscalOutcome` con l'esito; il numero di documento è vuoto
    ///   perché qui non si sta emettendo niente.
    /// - Throws: Un `HardwareIssue` se la RT non risponde o rifiuta la domanda.
    public func transmissionReport() async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.transmissionQuery(operatorID: profile.operatorID))
        let (esito, dettaglio) = Self.transmission(from: body)
        return FiscalOutcome(documentNumber: "", zNumber: element("zRepNumber", in: body),
                             transmission: esito, transmissionDetail: dettaglio,
                             transmissionDate: Self.transmissionDate(from: body),
                             rawResponse: body)
    }

    /// Traduce la risposta della RT in un esito di trasmissione.
    ///
    /// Convenzione delle RT italiane: `0` è «inviato e accettato», qualunque
    /// altro numero è un rifiuto o un invio non riuscito. Se l'elemento non c'è
    /// — o non è un numero — l'esito resta `sconosciuto` e il grezzo si
    /// conserva: non si indovina, si segnala che non si sa.
    ///
    /// Statica per essere provabile senza montare un driver e un server.
    static func transmission(from xml: String) -> (FiscalTransmission, String?) {
        guard let grezzo = elementValue("lastTransmissionOutcome", in: xml) else {
            return (.sconosciuto, nil)
        }
        guard let codice = Int(grezzo.trimmingCharacters(in: .whitespaces)) else {
            return (.sconosciuto, grezzo)
        }
        let data = elementValue("lastTransmissionDate", in: xml)
        let dettaglio = "esito \(codice)" + (data.map { " del \($0)" } ?? "")
        return (codice == 0 ? .ok : .errore, dettaglio)
    }

    /// Il giorno dell'ultimo invio, nel fuso del locale. Vale solo la forma
    /// `gg/mm/aaaa`, anche seguita dall'ora: con un'altra resta `nil`, e il testo
    /// si legge nel dettaglio.
    static func transmissionDate(from xml: String) -> Date? {
        guard let testo = elementValue("lastTransmissionDate", in: xml)?.prefix(10) else { return nil }
        let parti = testo.split(separator: "/", omittingEmptySubsequences: false)
        guard parti.map(\.count) == [2, 2, 4], let giorno = Int(parti[0]), let mese = Int(parti[1]),
              let anno = Int(parti[2]) else { return nil }
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "Europe/Rome") ?? .gmt
        let data = DateComponents(calendar: calendario, year: anno, month: mese, day: giorno)
        return data.isValidDate ? data.date : nil
    }

    @discardableResult
    private func send(_ xml: String) async throws -> String {
        guard let serviceURL else { throw HardwareIssue.misconfigured(endpoint: host) }
        var request = URLRequest(url: serviceURL)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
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
        return body
    }

    private func element(_ name: String, in xml: String) -> String? {
        Self.elementValue(name, in: xml)
    }

    /// Il contenuto di un elemento, come ``element(_:in:)`` ma statica: serve a
    /// `transmission(from:)`, che è statica per essere provabile da sola.
    static func elementValue(_ name: String, in xml: String) -> String? {
        guard let open = xml.range(of: "<\(name)>"),
              let close = xml.range(of: "</\(name)>", range: open.upperBound..<xml.endIndex)
        else { return nil }
        return String(xml[open.upperBound..<close.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
