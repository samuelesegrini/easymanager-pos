import Testing
@testable import EMMoney

@Test func formatsWholeAndFractionalAmounts() {
    #expect(Money(cents: 800).formatted() == "8,00")
    #expect(Money(cents: 1250).formatted() == "12,50")
    #expect(Money(cents: 5).formatted() == "0,05")
    #expect(Money(cents: 0).formatted() == "0,00")
}

@Test func sumsWithoutFloatingPointDrift() {
    let total = [Money(cents: 10), Money(cents: 20), Money(cents: 5)]
        .reduce(Money.zero, +)
    #expect(total.cents == 35)
}

@Test func formatsTheFullIntegerRangeWithoutOverflowing() {
    #expect(Money(cents: Int.min).formatted() == "-92233720368547758,08")
}
