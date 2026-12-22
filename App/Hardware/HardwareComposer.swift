import EMCore
import EMCoreDomain
import EMECR17
import EMEpsonEPOS
import EMFiscalIT
import EMHardwareKit
import EMMoney
import EMRCHPrintF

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
    }

    /// Costruisce l'hub dalle righe di configurazione.
    ///
    /// Un dispositivo rifiutato — tipicamente perché due righe puntano allo
    /// stesso host e quindi allo stesso ``HardwareDeviceID`` — **non** ferma la
    /// composizione: gli altri si registrano lo stesso e il problema arriva a
    /// schermo. Fermare tutto lascerebbe il locale senza stampanti per colpa di
    /// una riga sbagliata.
    static func build(from rows: [DeviceConfiguration]) async -> Result {
        let hub = HardwareHub()
        var rejected: [(row: DeviceConfiguration, reason: String)] = []

        for row in rows {
            do {
                switch (row.kind, row.driver) {
                case ("receipt_printer", "epson_epos"):
                    let printer = EpsonPrintDevice(host: row.host)
                    if let department = row.department {
                        try await hub.registerPrintDevice(printer, department: department)
                    }
                    if row.printsBill { try await hub.routePrints(for: preconti, to: printer) }
                    guard row.department != nil || row.printsBill else { continue }
                    if row.opensDrawer { try await hub.assignCashDrawer(to: printer.id) }
                case ("fiscal_register", "epson_fiscal"):
                    let register = EpsonFiscalDevice(host: row.host)
                    try await hub.registerFiscalDevice(register)
                    if row.opensDrawer { try await hub.assignCashDrawer(to: register.id) }
                case ("fiscal_register", "rch_printf"):
                    let register = RCHFiscalDevice(host: row.host)
                    try await hub.registerFiscalDevice(register)
                    if row.opensDrawer { try await hub.assignCashDrawer(to: register.id) }
                case ("payment_terminal", "ecr17"):
                    guard let terminal = row.terminalId else {
                        rejected.append((row, String(localized: "Manca il codice del terminale (TID).")))
                        continue
                    }
                    try await hub.registerPaymentDevice(ECR17PaymentDevice(configuration: ECR17Configuration(
                        host: row.host,
                        terminalID: terminal,
                        cashRegisterID: row.cashRegisterId ?? "1",
                        lrcMode: row.lrcMode.flatMap(ECR17LRCMode.init(rawValue:)) ?? .standard
                    )))
                default:
                    continue  // driver sconosciuto: resta non configurato, non si finge
                }
            } catch let issue as HardwareIssue {
                rejected.append((row, issue.displayMessage))
            } catch {
                rejected.append((row, error.messaggioPerOperatore))
            }
        }
        return Result(hub: hub, rejected: rejected)
    }

    /// L'hub soltanto, per i chiamanti che non mostrano i rifiuti.
    static func buildRegistry(from rows: [DeviceConfiguration]) async -> HardwareHub {
        await build(from: rows).hub
    }
}
