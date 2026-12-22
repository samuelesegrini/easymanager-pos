import EMHardwareKit
public import EMMoney
import Foundation

/// Documento fiscale da inviare a un ``FiscalDevice``.
///
/// Il wrapper permette ai flussi applicativi di parlare di "documento fiscale" senza
/// conoscere in anticipo se il driver deve emettere una vendita, un reso o un saldo di
/// sospeso. Il dispatch concreto resta nell'estensione di ``FiscalDevice/issue(_:)``.
public enum HardwareFiscalDocument: Sendable, Equatable {
    /// Vendita ordinaria saldata al momento dell'emissione.
    case sale(FiscalReceipt)
    /// Reso che rettifica un documento fiscale precedente.
    case refund(FiscalRefund)
    /// Documento di saldo che richiama un precedente non riscosso.
    case suspendedSettlement(FiscalReceipt)

    /// Ricevuta associata ai documenti di vendita, se presente.
    public var receipt: FiscalReceipt? {
        switch self {
        case .sale(let receipt), .suspendedSettlement(let receipt):
            receipt
        case .refund:
            nil
        }
    }

    /// Reso associato al documento, se il caso e' ``refund(_:)``.
    public var refund: FiscalRefund? {
        if case .refund(let refund) = self { refund } else { nil }
    }

    /// Totale monetario del documento, indipendentemente dal tipo fiscale.
    public var total: Money {
        switch self {
        case .sale(let receipt), .suspendedSettlement(let receipt):
            receipt.total
        case .refund(let refund):
            refund.total
        }
    }
}
