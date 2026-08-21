import Testing
import EMCore
import EMHardwareKit
@testable import EMCheckout

struct CheckoutPaymentPolicyTests {
    @Test func quotePaymentRejectsDisabledMethods() throws {
        let policy = CheckoutPaymentPolicy(enabledMethods: [.contanti])

        #expect(throws: CheckoutFailure.paymentMethodDisabled(.pos)) {
            try quotePayment(
                method: .pos,
                tendered: Money(cents: 500),
                outstanding: Money(cents: 500),
                policy: policy
            )
        }
    }

    @Test func quotePaymentCalculatesCashChangeWhenPolicyAllowsIt() throws {
        let policy = CheckoutPaymentPolicy(acceptsCashOverpaymentWithChange: true)

        let quote = try quotePayment(
            method: .contanti,
            tendered: Money(cents: 1_000),
            outstanding: Money(cents: 800),
            policy: policy
        )

        #expect(quote.amountToRecord == Money(cents: 800))
        #expect(quote.changeDue == Money(cents: 200))
    }

    @Test func quotePaymentCanRejectVoucherOverpayment() {
        let policy = CheckoutPaymentPolicy(acceptsVoucherOverpaymentWithoutChange: false)

        #expect(throws: CheckoutFailure.overpayment(
            method: .buonoPasto,
            amount: Money(cents: 1_000),
            outstanding: Money(cents: 800)
        )) {
            try quotePayment(
                method: .buonoPasto,
                tendered: Money(cents: 1_000),
                outstanding: Money(cents: 800),
                policy: policy
            )
        }
    }
}
