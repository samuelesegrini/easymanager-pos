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
