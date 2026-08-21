internal import Foundation
public import EMCore
public import EMHardwareKit

/// La mappa fra aliquote IVA percentuali e reparti configurati sulla RT.
public struct FiscalDepartmentMap: Sendable, Equatable {
    public let departmentsByVatRate: [Double: Int]
    public let defaultDepartment: Int

    public init(departmentsByVatRate: [Double: Int], defaultDepartment: Int) {
        self.departmentsByVatRate = departmentsByVatRate
        self.defaultDepartment = defaultDepartment
    }

    /// Restituisce il reparto configurato per l'aliquota o il reparto di fallback.
    public func department(forVat vat: Double) -> Int {
        departmentsByVatRate[vat, default: defaultDepartment]
    }
}

/// Configurazione fiscale della sede o postazione di cassa.
public struct FiscalProfile: Sendable, Equatable {
    public let departmentMap: FiscalDepartmentMap
    public let coverChargeVatRate: Double

    public init(departmentMap: FiscalDepartmentMap, coverChargeVatRate: Double) {
        self.departmentMap = departmentMap
        self.coverChargeVatRate = coverChargeVatRate
    }

    /// Profilo predefinito per ristorazione italiana: IVA 4%, 10%, 22% su reparti
    /// 1, 2, 3, con fallback al reparto 22% e coperto al 10%.
    public static let italianRestaurant = FiscalProfile(
        departmentMap: FiscalDepartmentMap(
            departmentsByVatRate: [4.00: 1, 10.00: 2, 22.00: 3],
            defaultDepartment: 3
        ),
        coverChargeVatRate: 10.00
    )
}

/// L'aliquota IVA **in percentuale** (come in `menu_items.vat_rate`, es. `10.00`,
/// `22.00`) mappata sul reparto fiscale della RT.
public func fiscalDepartment(
    forVat vat: Double,
    profile: FiscalProfile = .italianRestaurant
) -> Int {
    profile.departmentMap.department(forVat: vat)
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

/// Un documento fiscale non coerente con il conto che deve chiudere.
public enum FiscalReceiptValidationError: Error, Equatable, Sendable {
    /// La somma dei pagamenti, inclusi gli importi non riscossi, non pareggia il
    /// totale delle righe fiscali da battere.
    case unbalancedReceipt(expected: Money, actual: Money)
}

/// Costruisce un documento commerciale e verifica che pagamenti e non riscosso
/// pareggino il totale del conto prima che arrivi alla RT.
public func buildBalancedFiscalReceipt(
    bill: Bill,
    payments: [Payment],
    unpaid: Money = .zero,
    reference: FiscalReceipt.Reference? = nil,
    fiscalProfile: FiscalProfile = .italianRestaurant
) throws(FiscalReceiptValidationError) -> FiscalReceipt {
    let actual = payments.reduce(unpaid) { addMoney($0, Money(cents: $1.amountCents)) }
    guard actual == bill.total else {
        throw FiscalReceiptValidationError.unbalancedReceipt(expected: bill.total, actual: actual)
    }
    return buildFiscalReceipt(
        bill: bill,
        payments: payments,
        unpaid: unpaid,
        reference: reference,
        fiscalProfile: fiscalProfile
    )
}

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
/// - Parameter fiscalProfile: La configurazione dei reparti fiscali e dell'IVA
///   del coperto per la sede o postazione corrente.
public func buildFiscalReceipt(
    bill: Bill,
    payments: [Payment],
    unpaid: Money = .zero,
    reference: FiscalReceipt.Reference? = nil,
    fiscalProfile: FiscalProfile = .italianRestaurant
) -> FiscalReceipt {
    var lines = bill.lines.map {
        // Menu rows carry VAT rates; the RT needs the configured fiscal department.
        FiscalReceipt.Line(
            description: $0.name,
            quantity: $0.quantity,
            unitPrice: $0.unitPrice,
            department: fiscalDepartment(forVat: $0.vatRate, profile: fiscalProfile)
        )
    }
    if bill.coverCharge > .zero {
        lines.append(FiscalReceipt.Line(
            description: String(localized: "Coperto", bundle: .module),
            quantity: bill.covers,
            unitPrice: Money(cents: bill.coverChargeCents),
            department: fiscalDepartment(forVat: fiscalProfile.coverChargeVatRate, profile: fiscalProfile)
        ))
    }
    var righePagamento = payments.map {
        FiscalReceipt.Payment(method: fiscalMethod($0.method),
                              amount: Money(cents: $0.amountCents))
    }
    if unpaid > .zero {
        // Suspended bills are fiscal sales with an explicit unpaid amount.
        righePagamento.append(FiscalReceipt.Payment(method: .nonRiscosso, amount: unpaid))
    }
    return FiscalReceipt(lines: lines, payments: righePagamento, reference: reference)
}
