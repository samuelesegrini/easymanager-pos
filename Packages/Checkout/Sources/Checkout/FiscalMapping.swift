import Foundation
import EMCore
import EMHardwareKit

/// L'aliquota IVA **in percentuale** (come in `menu_items.vat_rate`, es. `10.00`,
/// `22.00`) mappata sul reparto fiscale della RT (configurazione del dispositivo).
/// Aliquote italiane comuni per la ristorazione; il default cade sul 22%.
// ponytail: mappa fissa v1; se il locale configura reparti diversi, renderla un dato di postazione.
public func fiscalDepartment(forVat vat: Double) -> Int {
    switch vat {
    case 4.00:  1
    case 10.00: 2
    case 22.00: 3
    default:    3
    }
}

/// Il metodo persistito (dato) tradotto nel metodo fiscale della RT.
public func fiscalMethod(_ method: PaymentMethodDB) -> PaymentMethod {
    switch method {
    case .contanti: .contanti
    case .pos:      .elettronico
    case .altro:    .nonRiscosso
    }
}

/// Costruisce il documento commerciale da battere: le righe del conto con il loro
/// reparto fiscale, e i pagamenti registrati tradotti nei metodi della RT.
public func buildFiscalReceipt(bill: Bill, payments: [Payment]) -> FiscalReceipt {
    FiscalReceipt(
        lines: bill.lines.map {
            FiscalReceipt.Line(description: $0.name, quantity: $0.quantity,
                               unitPrice: $0.unitPrice,
                               department: fiscalDepartment(forVat: $0.vatRate))
        },
        payments: payments.map {
            FiscalReceipt.Payment(method: fiscalMethod($0.method),
                                  amount: Money(cents: $0.amountCents))
        })
}
