import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros
import SwiftDiagnostics

/// L'implementazione di `#rpcParams`.
///
/// Deriva il nome del parametro dall'identificatore che gli si passa, così la
/// chiave non può più divergere dal valore. Accetta solo identificatori: le
/// etichette non sono un'opzione — una variadica di Swift
/// non ne ammette di arbitrarie — e va bene così: da `Self.iso.format(x)` non
/// si può dedurre come il database chiama quel parametro, quindi il valore si
/// lega prima a una locale col nome giusto.
public struct RPCParamsMacro: ExpressionMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        let argomenti = node.arguments

        guard !argomenti.isEmpty else {
            context.diagnose(Diagnostic(
                node: Syntax(node),
                message: Messaggio.senzaArgomenti))
            return "RPCParams([:])"
        }

        var voci: [String] = []
        for argomento in argomenti {
            guard let nome = nomeParametro(for: argomento, in: context, node: node) else {
                // La diagnostica l'ha già emessa `nomeParametro`. Si continua
                // per segnalare *tutti* gli argomenti sbagliati in un colpo,
                // invece di farne scoprire uno per compilazione.
                continue
            }
            voci.append("\"p_\(nome)\": \(argomento.expression.trimmedDescription)")
        }

        return "RPCParams([\(raw: voci.joined(separator: ", "))])"
    }

    /// Il nome del parametro, dall'identificatore.
    private static func nomeParametro(
        for argomento: LabeledExprSyntax,
        in context: some MacroExpansionContext,
        node: some FreestandingMacroExpansionSyntax
    ) -> String? {
        guard let identificatore = argomento.expression.as(DeclReferenceExprSyntax.self) else {
            context.diagnose(Diagnostic(
                node: Syntax(argomento.expression),
                message: Messaggio.serveUnIdentificatore))
            return nil
        }
        return snakeCase(identificatore.baseName.text)
    }

    /// `orderId` → `order_id`, `amountCents` → `amount_cents`.
    ///
    /// Le sequenze di maiuscole restano insieme (`docXMLId` → `doc_xml_id`):
    /// spezzarle darebbe `doc_x_m_l_id`, che non è come si chiama nessuna
    /// colonna di questo schema.
    static func snakeCase(_ identificatore: String) -> String {
        var risultato = ""
        let caratteri = Array(identificatore)
        for (indice, carattere) in caratteri.enumerated() {
            guard carattere.isUppercase else {
                risultato.append(carattere)
                continue
            }
            let precedenteEraMinuscolo = indice > 0 && caratteri[indice - 1].isLowercase
            let finisceUnaSigla = indice > 0 && indice + 1 < caratteri.count
                && caratteri[indice - 1].isUppercase && caratteri[indice + 1].isLowercase
            if precedenteEraMinuscolo || finisceUnaSigla {
                risultato.append("_")
            }
            risultato.append(Character(carattere.lowercased()))
        }
        return risultato
    }

    private enum Messaggio: String, DiagnosticMessage {
        case senzaArgomenti
        case serveUnIdentificatore

        var message: String {
            switch self {
            case .senzaArgomenti:
                "#rpcParams senza argomenti: una RPC senza parametri si chiama senza `params:`."
            case .serveUnIdentificatore:
                """
                Questo argomento non è un identificatore, quindi il nome del \
                parametro non si può dedurre. Legalo a una locale che si chiama \
                come il parametro del database: `let startsAt = \
                Self.iso.format(inizio)`, poi passa `startsAt`.
                """
            }
        }
        var diagnosticID: MessageID { MessageID(domain: "EMMacros", id: rawValue) }
        var severity: DiagnosticSeverity { .error }
    }
}

@main
struct EMMacrosPlugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [
        RPCParamsMacro.self,
        SplitWaysMacro.self,
        VatRateMacro.self,
        CoverChargeMacro.self,
    ]
}
