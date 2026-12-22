import EMCore
import EMCoreDomain
import EMCustomRT
import EMECR17
import EMEpsonEPOS
import EMESCPOS
import EMFiscalIT
import EMHardwareKit
import EMMoney
import EMRCHPrintF
import EMXonXoff

/// Traduce le righe di `devices` in driver concreti. È l'unico punto dell'app
/// che conosce i nomi dei driver: aggiungere una marca significa aggiungere un
/// package e un `case` qui.
enum HardwareComposer {
    /// Dove si stampano i preconti: non è un reparto, e nessun piatto ci va.
    static let preconti = "preconto"

    /// Il risultato della composizione: l'hub, più i dispositivi che non ci sono
    /// entrati e perché.
    struct Result: Sendable {
        /// L'hub con i driver che si sono potuti costruire.
        var hub: HardwareHub
        /// I dispositivi rifiutati, con il messaggio da mostrare a chi amministra.
        var rejected: [(row: DeviceConfiguration, reason: String)]
        /// I terminali di pagamento, nell'ordine in cui la cassa li propone.
        var terminali: [Terminale] = []
    }

    /// Un modo di pagare fra quelli configurati.
    struct Terminale: Sendable, Equatable {
        let id: HardwareDeviceID
        let nome: String
        let driver: String
    }

    /// I pagamenti in rete: chi li fa, e dove si mostra l'attesa.
    struct Online: Sendable {
        var servizio: any PagamentiOnlineData
        var attesa: AttesaPagamento?
    }

    /// I driver che passano da un servizio in rete.
    static let fornitoriOnline: Set<String> = ["sumup", "stripe", "satispay"]

    /// Costruisce l'hub dalle righe di configurazione.
    ///
    /// Un dispositivo rifiutato — tipicamente perché due righe puntano allo
    /// stesso host e quindi allo stesso ``HardwareDeviceID`` — **non** ferma la
    /// composizione: gli altri si registrano lo stesso e il problema arriva a
    /// schermo. Fermare tutto lascerebbe il locale senza stampanti per colpa di
    /// una riga sbagliata.
    static func build(from rows: [DeviceConfiguration], online: Online? = nil) async -> Result {
        let hub = HardwareHub()
        var rejected: [(row: DeviceConfiguration, reason: String)] = []
        var terminali: [Terminale] = []

        for row in rows {
            do {
                switch row.kind {
                case "receipt_printer":
                    guard let printer = stampante(row) else { continue }
                    if let department = row.department {
                        try await hub.registerPrintDevice(printer, department: department)
                    }
                    if row.printsBill { try await hub.routePrints(for: preconti, to: printer) }
                    guard row.department != nil || row.printsBill else { continue }
                    if row.opensDrawer { try await hub.assignCashDrawer(to: printer.id) }
                case "fiscal_register":
                    guard let register = registratore(row) else { continue }
                    try await hub.registerFiscalDevice(register)
                    if row.opensDrawer { try await hub.assignCashDrawer(to: register.id) }
                case "payment_terminal":
                    if row.driver == "ecr17", row.terminalId == nil {
                        rejected.append((row, String(localized: "Manca il codice del terminale (TID).")))
                        continue
                    }
                    guard let terminale = terminale(row, online: online) else { continue }
                    // Il primo è il principale; gli altri gli stanno accanto e
                    // chi incassa sceglie.
                    if terminali.isEmpty {
                        try await hub.registerPaymentDevice(terminale)
                    } else {
                        try await hub.registerAdditionalPaymentDevice(terminale)
                    }
                    terminali.append(Terminale(id: terminale.id, nome: row.name, driver: row.driver))
                default:
                    continue
                }
            } catch let issue as HardwareIssue {
                rejected.append((row, issue.displayMessage))
            } catch {
                rejected.append((row, error.messaggioPerOperatore))
            }
        }
        return Result(hub: hub, rejected: rejected, terminali: terminali)
    }

    // Un driver che non si conosce dà `nil`: il dispositivo resta non
    // configurato, non si finge.

    private static func stampante(_ row: DeviceConfiguration) -> (any PrintDevice)? {
        let lingua: ReceiptPrinterLanguage
        switch row.driver {
        case "epson_epos": return EpsonPrintDevice(host: row.host)
        case "escpos": lingua = .escPOS
        case "star": lingua = .star
        default: return nil
        }
        let profilo = ReceiptPrinterProfile(
            language: lingua,
            columns: row.paperColumns ?? 48,
            characters: row.characterSet.flatMap(ReceiptPrinterCharacters.init(rawValue:)) ?? .pc858
        )
        return row.connection == ModelloDispositivo.Connessione.bluetooth.rawValue
            ? ReceiptPrinter(connection: BluetoothPrinterConnection(nome: row.host), profile: profilo)
            : ReceiptPrinter(host: row.host, profile: profilo)
    }

    private static func registratore(_ row: DeviceConfiguration) -> (any FiscalDevice)? {
        switch row.driver {
        case "epson_fiscal": EpsonFiscalDevice(host: row.host)
        case "rch_printf": RCHFiscalDevice(host: row.host)
        case "custom_xml": CustomFiscalDevice(host: row.host, serialNumber: row.serialNumber)
        case "xonxoff_epson": XonXoffFiscalDevice(host: row.host, profile: .epson)
        case "xonxoff_dtr": XonXoffFiscalDevice(host: row.host, profile: .dtr)
        case "xonxoff_edit":
            XonXoffFiscalDevice(
                host: row.host,
                profile: row.cardPaymentCode.map { XonXoffProfile.edit.withCardPayment(code: $0) } ?? .edit)
        default: nil
        }
    }

    private static func terminale(_ row: DeviceConfiguration, online: Online?) -> (any PaymentDevice)? {
        if row.driver == "ecr17", let terminal = row.terminalId {
            return ECR17PaymentDevice(configuration: ECR17Configuration(
                host: row.host,
                terminalID: terminal,
                cashRegisterID: row.cashRegisterId ?? "1",
                lrcMode: row.lrcMode.flatMap(ECR17LRCMode.init(rawValue:)) ?? .standard
            ))
        }
        guard fornitoriOnline.contains(row.driver), let online else { return nil }
        return PagamentoOnline(
            dispositivo: row.id, nome: row.name, servizio: online.servizio, attesa: online.attesa)
    }

    /// L'identificativo con cui un terminale sta nell'hub, per ritrovarne lo stato.
    static func idTerminale(_ row: DeviceConfiguration) -> HardwareDeviceID? {
        fornitoriOnline.contains(row.driver)
            ? PagamentoOnline.identificativo(row.id)
            : terminale(row, online: nil)?.id
    }

    /// L'hub soltanto, per i chiamanti che non mostrano i rifiuti.
    static func buildRegistry(from rows: [DeviceConfiguration], online: Online? = nil) async -> HardwareHub {
        await build(from: rows, online: online).hub
    }
}
