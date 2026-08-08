#if FiscalDiagnostics
public import EMHardwareKit

/// Informazioni di controllo su un documento fiscale generato da EMCheckout.
///
/// Questa API è esposta solo abilitando il trait SwiftPM `FiscalDiagnostics`.
/// È utile in build diagnostiche, integrazioni con RT nuove e test dei pacchetti
/// che consumano EMCheckout.
@DebugDescription
public struct FiscalReceiptDiagnostics: Sendable, Equatable, CustomDebugStringConvertible {
    public let receiptTotal: Money
    public let paymentTotal: Money
    public let difference: Money
    public let lineCount: Int
    public let paymentCount: Int
    public let hasReference: Bool

    nonisolated public init(receipt: FiscalReceipt) {
        let total = receipt.total
        let paid = receipt.payments.reduce(Money.zero) { $0 + $1.amount }
        self.receiptTotal = total
        self.paymentTotal = paid
        self.difference = total - paid
        self.lineCount = receipt.lines.count
        self.paymentCount = receipt.payments.count
        self.hasReference = receipt.reference != nil
    }

    nonisolated public var isBalanced: Bool { difference == .zero }

    nonisolated public var debugDescription: String {
        "FiscalReceiptDiagnostics(lines: \(lineCount), payments: \(paymentCount), reference: \(hasReference))"
    }
}

/// Restituisce un riepilogo diagnostico del documento fiscale.
nonisolated public func diagnostics(for receipt: FiscalReceipt) -> FiscalReceiptDiagnostics {
    FiscalReceiptDiagnostics(receipt: receipt)
}
#endif
