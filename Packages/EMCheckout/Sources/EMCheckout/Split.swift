internal import Foundation
import EMHardwareKit
import EMFiscalIT
public import EMMoney

/// Un input non valido passato a una funzione di cassa.
public enum CheckoutInputError: Error, Equatable, Sendable {
    /// Lo split alla romana richiede almeno una quota.
    case invalidSplitWays(Int)
    /// Il conto contiene dati non accettabili per un flusso di cassa sicuro.
    case invalidBill([BillValidationError])
}

/// Divide un importo in `ways` quote intere di centesimi che sommano ESATTAMENTE
/// all'originale: il resto (centesimi non divisibili) va sulle prime quote, così
/// "10,00 in 3" fa 3,34 + 3,33 + 3,33 e non si perde un centesimo alla romana.
///
/// Usa ``validatedSplitEqually(_:ways:)`` quando `ways` arriva da input esterno e
/// vuoi gestire l'errore invece di fermare il programma.
public func splitEqually(_ amount: Money, ways n: Int) -> [Money] {
    precondition(n > 0, "il numero di quote deve essere positivo")
    return splitEquallyUnchecked(amount, ways: n)
}

/// Divide un importo in quote esatte, restituendo un errore tipizzato se il numero
/// di quote non è valido.
public func validatedSplitEqually(_ amount: Money, ways n: Int) throws(CheckoutInputError) -> [Money] {
    guard n > 0 else { throw CheckoutInputError.invalidSplitWays(n) }
    return splitEquallyUnchecked(amount, ways: n)
}

private func splitEquallyUnchecked(_ amount: Money, ways n: Int) -> [Money] {
    let base = amount.cents / n
    let remainder = amount.cents % n
    return (0..<n).map { Money(cents: base + ($0 < remainder ? 1 : 0)) }
}
