import Foundation
import EMHardwareKit

/// Divide un importo in `ways` quote intere di centesimi che sommano ESATTAMENTE
/// all'originale: il resto (centesimi non divisibili) va sulle prime quote, così
/// "10,00 in 3" fa 3,34 + 3,33 + 3,33 e non si perde un centesimo alla romana.
public func splitEqually(_ amount: Money, ways n: Int) -> [Money] {
    precondition(n > 0, "il numero di quote deve essere positivo")
    let base = amount.cents / n
    let remainder = amount.cents % n
    return (0..<n).map { Money(cents: base + ($0 < remainder ? 1 : 0)) }
}
