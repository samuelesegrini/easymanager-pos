import EMCore
import EMEpsonEPOS
import EMHardwareKit

/// Traduce le righe di `devices` in driver concreti. È l'unico punto dell'app
/// che conosce i nomi dei driver: aggiungere una marca significa aggiungere un
/// package e un `case` qui.
enum HardwareComposer {
    static func buildRegistry(from rows: [DeviceRow]) async -> HardwareRegistry {
        let registry = HardwareRegistry()
        for row in rows {
            switch (row.kind, row.driver) {
            case ("receipt_printer", "epson_epos"):
                if let department = row.department {
                    await registry.registerPrinter(EpsonReceiptPrinter(host: row.host),
                                                   department: department)
                }
            case ("fiscal_register", "epson_fiscal"):
                await registry.registerFiscalRegister(EpsonFiscalRegister(host: row.host))
            default:
                continue  // driver sconosciuto: resta non configurato, non si finge
            }
        }
        return registry
    }
}
