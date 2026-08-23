import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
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

    @Test func cashSuggestionsOnlyIncludeExactAmountWhenChangeIsDisabled() {
        let suggestions = checkoutTenderSuggestions(
            method: .contanti,
            outstanding: Money(cents: 780),
            policy: CheckoutPaymentPolicy(acceptsCashOverpaymentWithChange: false)
        )

        #expect(suggestions == [
            CheckoutTenderSuggestion(
                method: .contanti,
                tendered: Money(cents: 780),
                amountToRecord: Money(cents: 780),
                isExact: true
            )
        ])
    }

    @Test func cashSuggestionsIncludeRoundAmountsAndChangeWhenAllowed() {
        let suggestions = checkoutTenderSuggestions(
            method: .contanti,
            outstanding: Money(cents: 780),
            policy: CheckoutPaymentPolicy(acceptsCashOverpaymentWithChange: true),
            cashRoundings: [
                Money(cents: 500),
                Money(cents: 1_000),
                Money(cents: 2_000),
            ]
        )

        #expect(suggestions == [
            CheckoutTenderSuggestion(
                method: .contanti,
                tendered: Money(cents: 780),
                amountToRecord: Money(cents: 780),
                isExact: true
            ),
            CheckoutTenderSuggestion(
                method: .contanti,
                tendered: Money(cents: 1_000),
                amountToRecord: Money(cents: 780),
                changeDue: Money(cents: 220),
                isExact: false
            ),
            CheckoutTenderSuggestion(
                method: .contanti,
                tendered: Money(cents: 2_000),
                amountToRecord: Money(cents: 780),
                changeDue: Money(cents: 1_220),
                isExact: false
            ),
        ])
    }

    @Test func electronicSuggestionsUseExactOutstandingAmount() {
        let suggestions = checkoutTenderSuggestions(
            method: .pos,
            outstanding: Money(cents: 780)
        )

        #expect(suggestions == [
            CheckoutTenderSuggestion(
                method: .pos,
                tendered: Money(cents: 780),
                amountToRecord: Money(cents: 780),
                isExact: true
            )
        ])
    }
}
