internal import EMMoney
internal import Testing
@testable internal import EMEpsonEPOS

@Test func epsonXMLAmountsUseAFixedDotSeparatorAcrossTheFullIntegerRange() {
    #expect(Money(cents: 1_250).epsonXMLValue == "12.50")
    #expect(Money(cents: 5).epsonXMLValue == "0.05")
    #expect(Money(cents: Int.min).epsonXMLValue == "-92233720368547758.08")
}
