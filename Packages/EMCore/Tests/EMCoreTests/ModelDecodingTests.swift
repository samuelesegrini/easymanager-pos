import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Test func decodesMenuItemFromSupabaseJSON() throws {
    let json = Data("""
    {"id":"c0a80121-7ac0-4e1c-9b6d-000000000001",
     "category_id":"c0a80121-7ac0-4e1c-9b6d-000000000002",
     "name":"Margherita","price_cents":800,"vat_rate":10.0,
     "department":"pizzeria","variants":[],"allergens":["glutine"],
     "sold_out":false,"sort":0}
    """.utf8)
    let item = try EMJSON.decoder.decode(MenuItem.self, from: json)
    #expect(item.name == "Margherita")
    #expect(item.priceCents == 800)
    #expect(item.department == "pizzeria")
    #expect(item.allergens == [.glutine])
}

@Test func decodesStation() throws {
    let json = Data("""
    {"id":"c0a80121-7ac0-4e1c-9b6d-000000000003","name":"Cassa dev",
     "role":"cassa","department":null,
     "auth_user_id":null,"created_at":"2026-07-19T10:00:00Z"}
    """.utf8)
    let s = try EMJSON.decoder.decode(Station.self, from: json)
    #expect(s.role == .cassa)
}

@Test func decodesDayReportFromReportDay() throws {
    // La forma di `report_day` dopo la 00035, presa dall'harness check_report_db.sh.
    let json = Data("""
    {"giornata":"2001-03-10","venduto_cents":1720,"incassato_cents":1320,
     "conti":2,"coperti":3,"scontrino_medio_cents":860,"sconti_cents":100,
     "mance_cents":50,"resi_cents":300,
     "settimana_prima":{"giornata":"2001-03-03","venduto_cents":120,
                        "incassato_cents":120,"conti":1,"coperti":1},
     "per_metodo":[{"metodo":"contanti","totale_cents":1000,"movimenti":1},
                   {"metodo":"buono_pasto","totale_cents":120,"movimenti":1}],
     "per_ora":[{"ora":21,"venduto_cents":1720,"conti":2}],
     "piatti":[{"nome":"Bruschetta","pezzi":2,"venduto_cents":1300}],
     "camerieri":[{"nome":"Mario","conti":1,"coperti":2,"venduto_cents":1600},
                  {"nome":null,"conti":1,"coperti":1,"venduto_cents":120}],
     "tempi":[{"reparto":"cucina","righe":2,"attesa_secondi":600,
               "preparazione_secondi":null,"attesa_massima_secondi":900}]}
    """.utf8)
    let report = try EMJSON.decoder.decode(DayReport.self, from: json)
    #expect(Reports.dayString(report.day) == "2001-03-10")
    #expect(report.soldCents == 1720)
    #expect(report.collectedCents == 1320)
    #expect(report.averageBillCents == 860)
    #expect(report.refundsCents == 300)
    #expect(report.previousWeek?.soldCents == 120)
    #expect(report.byMethod.map(\.method) == [.contanti, .buonoPasto])
    #expect(report.byMethod.last?.totalCents == 120)
    #expect(report.byHour.first?.hour == 21)
    #expect(report.topItems.first?.pieces == 2)
    #expect(report.waiters.last?.name == nil)
    #expect(report.prepTimes.first?.prepSeconds == nil)
    #expect(report.prepTimes.first?.maxWaitSeconds == 900)
}

@Test func decodesDayReportFromTheOlderReportDay() throws {
    // Un database alla 00030: niente sconti, mance, resi, confronto, camerieri.
    let json = Data("""
    {"giornata":"2026-08-05","venduto_cents":0,"incassato_cents":0,"conti":0,
     "coperti":0,"scontrino_medio_cents":null,"per_metodo":[],"per_ora":[],
     "piatti":[],"tempi":[]}
    """.utf8)
    let report = try EMJSON.decoder.decode(DayReport.self, from: json)
    #expect(report.averageBillCents == nil)
    #expect(report.previousWeek == nil)
    #expect(report.waiters.isEmpty)
    #expect(report.tipsCents == 0)
}

@Test func decodesPeriodFromReportRange() throws {
    let json = Data("""
    [{"giornata":"2001-03-10","venduto_cents":1720,"incassato_cents":1320,
      "conti":2,"coperti":3,"resi_cents":300,
      "per_metodo":[{"metodo":"pos","totale_cents":500,"movimenti":1}]}]
    """.utf8)
    let period = try EMJSON.decoder.decode([PeriodDay].self, from: json)
    #expect(period.count == 1)
    #expect(period[0].collected(by: .pos) == 500)
    #expect(period[0].collected(by: .contanti) == 0)
}

@Test func decodesActionLogEntryFromActionLogBetween() throws {
    let json = Data("""
    [{"id":7,"at":"2026-12-16T21:15:03.123456+00:00","action":"riscatto_punti",
      "staff_id":"c0a80121-7ac0-4e1c-9b6d-000000000001","staff_name":"Anna",
      "station_role":"cassa","order_id":null,"amount_cents":500,
      "detail":{"cliente":"c0a80121-7ac0-4e1c-9b6d-000000000002","punti":50,"nota":null}},
     {"id":6,"at":"2026-12-16T21:10:00+00:00","action":"pin_errato",
      "staff_id":null,"staff_name":null,"station_role":"sala","order_id":null,
      "amount_cents":null,"detail":{}}]
    """.utf8)
    let entries = try EMJSON.decoder.decode([ActionLogEntry].self, from: json)
    #expect(entries.map(\.action) == [.riscattoPunti, .pinErrato])
    #expect(entries[0].staffName == "Anna")
    #expect(entries[0].amountCents == 500)
    #expect(entries[0].detail["punti"] == "50")
    #expect(entries[0].detail["nota"] == nil)
    #expect(entries[1].staffId == nil)
}

@Test func decodesItemsToMapAndRetryOutcome() throws {
    let items = try EMJSON.decoder.decode([ExternalItemToMap].self, from: Data("""
    [{"source":"deliverect","external_ref":"SKU-9","external_name":null,"eventi":3,
      "ultimo":"2026-12-16T20:10:00+00:00"}]
    """.utf8))
    #expect(items.first?.id == "deliverect:SKU-9")
    #expect(items.first?.eventi == 3)
    #expect(items.first?.externalName == nil)

    let fallita = try EMJSON.decoder.decode(RetryOutcome.self, from: Data("""
    {"ok":false,"id":null,"error":"piatto esterno non mappato: SKU-9"}
    """.utf8))
    #expect(!fallita.ok)
    #expect(fallita.error?.contains("SKU-9") == true)
}
