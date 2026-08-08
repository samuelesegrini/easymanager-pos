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
    case .contanti:   .contanti
    case .pos:        .elettronico
    case .altro:      .nonRiscosso
    case .buonoPasto: .buonoPasto
    }
}

/// L'aliquota del coperto: 10%, la stessa della somministrazione. Il coperto è un
/// servizio accessorio al pasto e segue l'aliquota del pasto.
// ponytail: costante v1, come la mappa dei reparti qui sopra; diventa un dato di
// postazione insieme a quella, se e quando il locale ne configura di diverse.
private let coverChargeVat = 10.00

/// Costruisce il documento commerciale da battere: le righe del conto con il loro
/// reparto fiscale, il coperto come ultima riga, e i pagamenti registrati tradotti
/// nei metodi della RT.
///
/// Il coperto è dovuto ma non è una riga d'ordine: senza questa riga la RT
/// batterebbe un totale più basso di quanto si è incassato.
/// - Parameter bill: Il conto da battere: righe e coperto.
/// - Parameter payments: I pagamenti registrati, tradotti nei metodi della RT
///   con ``fiscalMethod(_:)``.
/// - Parameter unpaid: L'importo lasciato in sospeso, che entra sul documento
///   come `PaymentMethod.nonRiscosso`. È così che un conto sospeso si
///   registra: la vendita risulta il giorno del pasto, e l'incasso di giorni
///   dopo non è una seconda vendita. `.zero` (il default) per un conto saldato.
/// - Parameter reference: Gli estremi del documento richiamato, quando questo è
///   il **saldo** di un corrispettivo prima non riscosso.
public func buildFiscalReceipt(bill: Bill, payments: [Payment],
                               unpaid: Money = .zero,
                               reference: FiscalReceipt.Reference? = nil) -> FiscalReceipt {
    var lines = bill.lines.map {
        FiscalReceipt.Line(description: $0.name, quantity: $0.quantity,
                           unitPrice: $0.unitPrice,
                           department: fiscalDepartment(forVat: $0.vatRate))
    }
    if bill.coverCharge > .zero {
        lines.append(FiscalReceipt.Line(
            description: String(localized: "Coperto", bundle: .module),
            quantity: bill.covers, unitPrice: Money(cents: bill.coverChargeCents),
            department: fiscalDepartment(forVat: coverChargeVat)))
    }
    var righePagamento = payments.map {
        FiscalReceipt.Payment(method: fiscalMethod($0.method),
                              amount: Money(cents: $0.amountCents))
    }
    if unpaid > .zero {
        righePagamento.append(FiscalReceipt.Payment(method: .nonRiscosso, amount: unpaid))
    }
    return FiscalReceipt(lines: lines, payments: righePagamento, reference: reference)
}
