import XCTest
import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
@testable import EMMacrosPlugin

final class DomainLiteralMacroTests: XCTestCase {
    private let macros: [String: any Macro.Type] = [
        "splitWays": SplitWaysMacro.self,
        "vatRate": VatRateMacro.self,
        "coverCharge": CoverChargeMacro.self,
    ]

    func testSplitWaysExpandsPositiveLiteral() {
        assertMacroExpansion(
            "#splitWays(3)",
            expandedSource: "3",
            macros: macros
        )
    }

    func testSplitWaysRejectsZero() {
        assertMacroExpansion(
            "#splitWays(0)",
            expandedSource: "1",
            diagnostics: [
                DiagnosticSpec(message: "#splitWays accetta solo valori positivi.", line: 1, column: 1)
            ],
            macros: macros
        )
    }

    func testSplitWaysRejectsExtraArguments() {
        assertMacroExpansion(
            "#splitWays(2, 3)",
            expandedSource: "1",
            diagnostics: [
                DiagnosticSpec(message: "#splitWays richiede un solo argomento.", line: 1, column: 1)
            ],
            macros: macros
        )
    }

    func testVatRateAllowsCommonItalianRestaurantRates() {
        assertMacroExpansion(
            "#vatRate(10)",
            expandedSource: "10.0",
            macros: macros
        )
    }

    func testVatRateWarnsOnUnknownRate() {
        assertMacroExpansion(
            "#vatRate(12.5)",
            expandedSource: "12.5",
            diagnostics: [
                DiagnosticSpec(
                    message: "Aliquota IVA non presente nel profilo ristorazione italiano predefinito; verifica la configurazione fiscale della sede.",
                    line: 1,
                    column: 1,
                    severity: .warning
                )
            ],
            macros: macros
        )
    }

    func testVatRateRejectsMissingArgument() {
        assertMacroExpansion(
            "#vatRate()",
            expandedSource: "22.0",
            diagnostics: [
                DiagnosticSpec(message: "#vatRate richiede un solo argomento.", line: 1, column: 1)
            ],
            macros: macros
        )
    }

    func testCoverChargeRejectsNegativeCents() {
        assertMacroExpansion(
            "#coverCharge(cents: -250)",
            expandedSource: "0",
            diagnostics: [
                DiagnosticSpec(message: "#coverCharge(cents:) non accetta importi negativi.", line: 1, column: 1)
            ],
            macros: macros
        )
    }

    func testCoverChargeRequiresCentsLabel() {
        assertMacroExpansion(
            "#coverCharge(250)",
            expandedSource: "0",
            diagnostics: [
                DiagnosticSpec(message: "#coverCharge richiede l'etichetta `cents:`.", line: 1, column: 1)
            ],
            macros: macros
        )
    }
}
