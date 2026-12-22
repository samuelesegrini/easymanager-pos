import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

/// Le forme della 0.5 come escono dal database: se una chiave cambiasse nome, la
/// quadratura mostrerebbe zeri invece di un errore.
@Suite("Cassa 0.5 — i valori del database")
struct CashRegisterTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try EMJSON.decoder.decode(type, from: Data(json.utf8))
    }

    @Test("I conti di cassa si leggono con le chiavi della 00044")
    func totals() throws {
        let totals = try decode(CashSessionTotals.self, """
        {"fondo_cents":10000,"contanti_cents":25000,"resi_contanti_cents":1000,
         "versamenti_cents":500,"prelievi_cents":2000,"contante_atteso_cents":32500,
         "pos_atteso_cents":48000,"fiscale_atteso_cents":72000,"emergenza_cents":3000,
         "pos_da_verificare":1}
        """)
        #expect(totals == CashSessionTotals(
            floatCents: 10_000, cashCents: 25_000, cashRefundsCents: 1_000,
            depositsCents: 500, withdrawalsCents: 2_000, expectedCashCents: 32_500,
            expectedPosCents: 48_000, expectedFiscalCents: 72_000, emergencyCents: 3_000,
            pendingCardPayments: 1))
    }

    @Test("Con la cassa chiusa i conti non ci sono, e non è un errore")
    func noTotals() throws {
        #expect(try decode(CashSessionTotals?.self, "null") == nil)
    }

    @Test("Una differenza c'è solo se si è contato")
    func differences() throws {
        let session = try decode(CashSession.self, """
        {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","opened_at":"2026-12-22T09:00:00+00:00",
         "opened_by":null,"float_cents":10000,"closed_at":"2026-12-22T23:10:00.123456+00:00",
         "closed_by":null,"expected_cash_cents":32500,"counted_cash_cents":32000,
         "expected_pos_cents":48000,"counted_pos_cents":null,"expected_fiscal_cents":72000,
         "counted_fiscal_cents":72000,"z_number":"0412","note":null}
        """)
        #expect(session.cashDifferenceCents == -500)
        #expect(session.posDifferenceCents == nil)
        #expect(session.fiscalDifferenceCents == 0)
    }

    @Test("La scomposizione per aliquota fa il giro completo con le chiavi del database")
    func vatAmounts() throws {
        let data = try EMJSON.encoder.encode([VATAmount(rate: 10, grossCents: 1_100)])
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"lordo_cents\":1100"))
        #expect(text.contains("\"aliquota\":10"))
        #expect(try decode([VATAmount].self, text) == [VATAmount(rate: 10, grossCents: 1_100)])
    }

    @Test("Un'aliquota sconosciuta resta sconosciuta, non diventa zero")
    func vatDays() throws {
        let rows = try decode([VATDay].self, """
        [{"giornata":"2026-12-22","aliquota":10.0,"vendite_cents":11000,"emergenza_cents":1100,
          "da_regolarizzare_cents":1100,"resi_cents":1100,"netto_cents":11000,"imponibile_cents":10000},
         {"giornata":"2026-12-22","aliquota":null,"vendite_cents":500,"emergenza_cents":0,
          "da_regolarizzare_cents":0,"resi_cents":0,"netto_cents":500,"imponibile_cents":null}]
        """)
        #expect(rows[0].vatCents == 1_000)
        #expect(rows[1].rate == nil)
        #expect(rows[1].vatCents == nil)
        #expect(Set(rows.map(\.id)).count == 2)
    }

    @Test("Una vendita in emergenza aspetta il documento finché non lo ha")
    func emergencyDocument() throws {
        func document(_ regularized: String) throws -> FiscalDocument {
            try decode(FiscalDocument.self, """
            {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","kind":"emergenza",
             "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","parent_document_id":null,
             "doc_number":null,"doc_date":"2026-12-22","total_cents":1100,
             "transmission_status":"sconosciuto","transmission_detail":"RT spenta",
             "created_at":"2026-12-22T20:00:00+00:00",
             "vat_breakdown":[{"aliquota":10,"lordo_cents":1100}],
             "refund_method":null,\(regularized)}
            """)
        }
        let open = try document(#""regularized_at":null,"regularized_reference":null"#)
        #expect(open.needsRegularization)
        #expect(open.vatBreakdown == [VATAmount(rate: 10, grossCents: 1_100)])
        let done = try document(
            #""regularized_at":"2026-12-23T09:00:00+00:00","regularized_reference":"17""#)
        #expect(!done.needsRegularization)
    }

    @Test("Svuotare un campo del dispositivo manda null, non lo omette")
    func deviceNulls() throws {
        let record = DeviceRecord(domain: DeviceConfiguration(
            id: UUID(), name: "POS", kind: "payment_terminal", driver: "ecr17",
            host: "192.168.1.60:10000", department: nil, active: true, lrcMode: "stx"))
        let text = String(decoding: try EMJSON.encoder.encode(record), as: UTF8.self)
        #expect(text.contains("\"terminal_id\":null"))
        #expect(text.contains("\"department\":null"))
        #expect(text.contains("\"lrc_mode\":\"stx\""))
        #expect(text.contains("\"prints_bill\":false"))
        #expect(text.contains("\"connection\":\"rete\""))
        #expect(text.contains("\"card_payment_code\":null"))
        #expect(record.domain.connection == "rete")
    }

    @Test("Solo i due stati senza esito tengono fermo il conto")
    func openAttempts() {
        #expect(PosAttemptStatus.allCases.filter(\.isOpen) == [.inCorso, .incerto])
    }
}
