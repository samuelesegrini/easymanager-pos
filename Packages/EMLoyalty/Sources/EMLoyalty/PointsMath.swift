import Foundation
import EMHardwareKit
import EMMoney

/// Lo sconto corrispondente a dei punti, in denaro.
///
/// Centesimi interi: il denaro non passa mai per la virgola mobile. Punti negativi
/// non esistono come sconto, valgono zero.
public func discount(points: Int, pointValueCents: Int) -> Money {
    Money(cents: max(0, points) * max(0, pointValueCents))
}

/// Quanti punti ha senso riscattare adesso.
///
/// Mai più del saldo, e mai più di quanto resta da pagare: uno sconto che supera
/// il conto darebbe resto in regalo. La divisione intera tronca per difetto, così
/// lo sconto risultante sta sempre dentro il residuo.
public func maxRedeemable(points: Int, pointValueCents: Int, outstanding: Money) -> Int {
    guard pointValueCents > 0, outstanding > .zero, points > 0 else { return 0 }
    return min(points, outstanding.cents / pointValueCents)
}

/// I punti maturati da un incasso, secondo le regole configurate.
///
/// Rispecchia il calcolo del trigger sul database (`accrue_loyalty_points`), che
/// resta la fonte di verità: qui serve solo per mostrare l'anteprima in cassa.
public func pointsEarned(amountCents: Int, centsPerPoint: Int) -> Int {
    guard centsPerPoint > 0, amountCents > 0 else { return 0 }
    return amountCents / centsPerPoint
}
