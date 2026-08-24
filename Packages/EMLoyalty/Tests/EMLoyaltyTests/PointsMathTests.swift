import Foundation
import Testing
import EMHardwareKit
import EMMoney
@testable import EMLoyalty

struct PointsMathTests {
    @Test func discountIsPointsTimesValue() {
        #expect(discount(points: 10, pointValueCents: 5) == Money(cents: 50))
        #expect(discount(points: 0, pointValueCents: 5) == .zero)
        #expect(discount(points: -3, pointValueCents: 5) == .zero)   // niente sconti negativi
    }

    @Test func neverRedeemsMoreThanTheBillOrTheBalance() {
        // Saldo grande, conto piccolo: si riscatta solo quanto copre il resto.
        #expect(maxRedeemable(points: 1000, pointValueCents: 5, outstanding: Money(cents: 30)) == 6)
        // Conto grande, saldo piccolo: limita il saldo.
        #expect(maxRedeemable(points: 7, pointValueCents: 5, outstanding: Money(cents: 10_000)) == 7)
        // Resto zero: niente da riscattare (uno sconto darebbe resto in regalo).
        #expect(maxRedeemable(points: 100, pointValueCents: 5, outstanding: .zero) == 0)
        // Saldo zero: niente.
        #expect(maxRedeemable(points: 0, pointValueCents: 5, outstanding: Money(cents: 500)) == 0)
    }

    @Test func redeemableNeverExceedsTheOutstandingOnceConverted() {
        // Il caso che conta davvero: lo sconto risultante non supera mai il conto.
        for resto in [1, 4, 5, 6, 99, 100, 12_345] {
            let punti = maxRedeemable(points: 1_000_000, pointValueCents: 5,
                                      outstanding: Money(cents: resto))
            #expect(discount(points: punti, pointValueCents: 5).cents <= resto)
        }
    }

    @Test func pointsEarnedFollowTheConfiguredRate() {
        #expect(pointsEarned(amountCents: 1000, centsPerPoint: 100) == 10)
        #expect(pointsEarned(amountCents: 199, centsPerPoint: 100) == 1)   // si tronca, non si arrotonda
        #expect(pointsEarned(amountCents: 50, centsPerPoint: 100) == 0)
        #expect(pointsEarned(amountCents: 1000, centsPerPoint: 0) == 0)    // configurazione rotta: zero
    }
}
