import XCTest
import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
@testable import EMMacrosPlugin

// XCTest e non Swift Testing, ed è deliberato: `assertMacroExpansion` segnala
// gli scostamenti con `XCTFail`, e sotto Swift Testing un XCTFail fuori da un
// XCTestCase non fallisce — diventa un warning «An API was misused» e il test
// passa lo stesso. Scritti con `@Test`, questi sette non potevano fallire:
// verificato mettendo un'attesa sbagliata di proposito e vedendola passare.
//
// È il genere di test che dà confidenza senza darne, e vale la pena dirlo qui
// perché la tentazione di uniformarli al resto del progetto tornerà.
final class RPCParamsMacroTests: XCTestCase {
    private let macro: [String: any Macro.Type] = ["rpcParams": RPCParamsMacro.self]

    /// Il caso normale: la chiave viene dall'identificatore, quindi non può
    /// divergere dal valore.
    func testDeriveIlNomeDallIdentificatore() {
        assertMacroExpansion(
            "#rpcParams(orderId, amountCents, staffId)",
            expandedSource: #"RPCParams(["p_order_id": orderId, "p_amount_cents": amountCents, "p_staff_id": staffId])"#,
            macros: macro)
    }

    func testUnSoloArgomento() {
        assertMacroExpansion(
            "#rpcParams(orderId)",
            expandedSource: #"RPCParams(["p_order_id": orderId])"#,
            macros: macro)
    }

    /// Il punto della macro: da un'espressione qualsiasi il nome del parametro
    /// non si può dedurre, e indovinarlo sarebbe peggio che chiedere. Errore di
    /// compilazione, non un `p_qualcosa` inventato.
    func testUnEspressioneNonEUnIdentificatore() {
        assertMacroExpansion(
            "#rpcParams(Self.iso.format(inizio))",
            expandedSource: "RPCParams([])",
            diagnostics: [
                DiagnosticSpec(
                    message: """
                    Questo argomento non è un identificatore, quindi il nome del \
                    parametro non si può dedurre. Legalo a una locale che si chiama \
                    come il parametro del database: `let startsAt = \
                    Self.iso.format(inizio)`, poi passa `startsAt`.
                    """,
                    line: 1, column: 12)
            ],
            macros: macro)
    }

    /// Gli argomenti sbagliati si segnalano tutti insieme, non uno per
    /// compilazione.
    func testDueEspressioniDannoDueDiagnostiche() {
        assertMacroExpansion(
            "#rpcParams(a.b(), c.d())",
            expandedSource: "RPCParams([])",
            diagnostics: [
                DiagnosticSpec(message: messaggioAtteso, line: 1, column: 12),
                DiagnosticSpec(message: messaggioAtteso, line: 1, column: 19),
            ],
            macros: macro)
    }

    func testNessunArgomentoEUnErrore() {
        assertMacroExpansion(
            "#rpcParams()",
            expandedSource: "RPCParams([:])",
            diagnostics: [
                DiagnosticSpec(
                    message: "#rpcParams senza argomenti: una RPC senza parametri si chiama senza `params:`.",
                    line: 1, column: 1)
            ],
            macros: macro)
    }

    // MARK: - La conversione dei nomi

    func testSnakeCaseSuiNomiVeriDelloSchema() {
        XCTAssertEqual(RPCParamsMacro.snakeCase("orderId"), "order_id")
        XCTAssertEqual(RPCParamsMacro.snakeCase("amountCents"), "amount_cents")
        XCTAssertEqual(RPCParamsMacro.snakeCase("posReference"), "pos_reference")
        XCTAssertEqual(RPCParamsMacro.snakeCase("parentDocumentId"), "parent_document_id")
        XCTAssertEqual(RPCParamsMacro.snakeCase("tz"), "tz")
    }

    /// Le sigle restano insieme: `doc_x_m_l_id` non è come si chiama nessuna
    /// colonna di questo schema.
    func testLeSigleNonSiSpezzanoLetteraPerLettera() {
        XCTAssertEqual(RPCParamsMacro.snakeCase("docXMLId"), "doc_xml_id")
        XCTAssertEqual(RPCParamsMacro.snakeCase("rawXML"), "raw_xml")
    }

    private let messaggioAtteso = """
        Questo argomento non è un identificatore, quindi il nome del \
        parametro non si può dedurre. Legalo a una locale che si chiama \
        come il parametro del database: `let startsAt = \
        Self.iso.format(inizio)`, poi passa `startsAt`.
        """
}
