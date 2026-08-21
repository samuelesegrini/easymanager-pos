import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros
import SwiftDiagnostics

public struct SplitWaysMacro: ExpressionMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard node.arguments.count == 1 else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.splitWaysRequiresOneArgument))
            return "1"
        }
        guard let ways = integerLiteral(from: node.arguments.first?.expression) else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.splitWaysRequiresLiteral))
            return "1"
        }
        guard ways > 0 else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.splitWaysMustBePositive))
            return "1"
        }
        return "\(raw: ways)"
    }
}

public struct VatRateMacro: ExpressionMacro {
    private static let commonItalianRestaurantRates: Set<Double> = [4.00, 10.00, 22.00]

    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard node.arguments.count == 1 else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.vatRateRequiresOneArgument))
            return "22.0"
        }
        guard let rate = doubleLiteral(from: node.arguments.first?.expression) else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.vatRateRequiresLiteral))
            return "22.0"
        }
        guard rate >= 0 else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.vatRateMustNotBeNegative))
            return "22.0"
        }
        if !commonItalianRestaurantRates.contains(rate) {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.vatRateUnknown))
        }
        return "\(raw: rate)"
    }
}

public struct CoverChargeMacro: ExpressionMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard node.arguments.count == 1 else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.coverChargeRequiresOneArgument))
            return "0"
        }
        guard node.arguments.first?.label?.text == "cents" else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.coverChargeRequiresCentsLabel))
            return "0"
        }
        guard let cents = integerLiteral(from: node.arguments.first?.expression) else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.coverChargeRequiresLiteral))
            return "0"
        }
        guard cents >= 0 else {
            context.diagnose(Diagnostic(node: Syntax(node), message: DomainDiagnostic.coverChargeMustNotBeNegative))
            return "0"
        }
        return "\(raw: cents)"
    }
}

private func integerLiteral(from expression: ExprSyntax?) -> Int? {
    guard let expression else { return nil }
    return Int(expression.trimmedDescription.replacing("_", with: ""))
}

private func doubleLiteral(from expression: ExprSyntax?) -> Double? {
    guard let expression else { return nil }
    return Double(expression.trimmedDescription.replacing("_", with: ""))
}

private enum DomainDiagnostic: String, DiagnosticMessage {
    case splitWaysRequiresOneArgument
    case splitWaysRequiresLiteral
    case splitWaysMustBePositive
    case vatRateRequiresOneArgument
    case vatRateRequiresLiteral
    case vatRateMustNotBeNegative
    case vatRateUnknown
    case coverChargeRequiresOneArgument
    case coverChargeRequiresCentsLabel
    case coverChargeRequiresLiteral
    case coverChargeMustNotBeNegative

    var message: String {
        switch self {
        case .splitWaysRequiresOneArgument:
            "#splitWays richiede un solo argomento."
        case .splitWaysRequiresLiteral:
            "#splitWays richiede un intero letterale."
        case .splitWaysMustBePositive:
            "#splitWays accetta solo valori positivi."
        case .vatRateRequiresOneArgument:
            "#vatRate richiede un solo argomento."
        case .vatRateRequiresLiteral:
            "#vatRate richiede un numero letterale."
        case .vatRateMustNotBeNegative:
            "#vatRate non accetta aliquote negative."
        case .vatRateUnknown:
            "Aliquota IVA non presente nel profilo ristorazione italiano predefinito; verifica la configurazione fiscale della sede."
        case .coverChargeRequiresOneArgument:
            "#coverCharge richiede un solo argomento."
        case .coverChargeRequiresCentsLabel:
            "#coverCharge richiede l'etichetta `cents:`."
        case .coverChargeRequiresLiteral:
            "#coverCharge(cents:) richiede un intero letterale."
        case .coverChargeMustNotBeNegative:
            "#coverCharge(cents:) non accetta importi negativi."
        }
    }

    var diagnosticID: MessageID { MessageID(domain: "EMMacros", id: rawValue) }

    var severity: DiagnosticSeverity {
        switch self {
        case .vatRateUnknown:
            .warning
        default:
            .error
        }
    }
}
