public import EMMoney

/// Quanto di un documento sta su un'aliquota, IVA compresa.
public struct CheckoutVATAmount: Sendable, Equatable {
    /// L'aliquota in percentuale, per esempio `10`.
    public let rate: Double
    public let gross: Money

    public init(rate: Double, gross: Money) {
        self.rate = rate
        self.gross = gross
    }
}

/// Lo scomposto per aliquota delle righe mandate alla RT.
///
/// Parte dal **reparto** e non dall'aliquota del piatto: è il reparto che la RT
/// dichiara, e un'aliquota senza un reparto suo finisce su quello di riserva. Un
/// riepilogo che dicesse altro non tornerebbe con la chiusura.
public func checkoutVATBreakdown(
    of lines: [CheckoutFiscalReceipt.Line],
    profile: FiscalProfile = .italianRestaurant
) -> [CheckoutVATAmount] {
    let map = profile.departmentMap.departmentsByVatRate
    let grouped = Dictionary(grouping: lines) { line in
        // Due aliquote sullo stesso reparto sono un errore di configurazione:
        // si prende la più alta, che non dichiara meno del dovuto.
        map.filter { $0.value == line.department }.keys.max() ?? 0
    }
    return grouped
        .map { rate, lines in
            CheckoutVATAmount(rate: rate, gross: lines.reduce(.zero) { addMoney($0, $1.total) })
        }
        .sorted { $0.rate < $1.rate }
}
