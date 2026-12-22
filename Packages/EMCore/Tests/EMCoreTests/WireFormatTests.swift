import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

// I payload di questo file sono stati **catturati dal Supabase locale** il
// 2026-08-06, non scritti a memoria:
//
//   TOK=$(curl -s -X POST "http://127.0.0.1:54321/auth/v1/token?grant_type=password" \
//     -H "apikey: $ANON" -H "Content-Type: application/json" \
//     -d '{"email":"admin@dev.local","password":"dev-password"}' | jq -r .access_token)
//   curl -s -H "apikey: $ANON" -H "Authorization: Bearer $TOK" \
//     "http://127.0.0.1:54321/rest/v1/table_status?limit=1" | jq .
//
// È il contratto di decodifica di EMCore. Non si modifica per far passare un
// refactor: se un cambiamento lo rompe, è il cambiamento a essere sbagliato.

private func decodifica<T: Decodable>(_ tipo: T.Type, _ json: String) throws -> T {
    try EMJSON.decoder.decode(tipo, from: Data(json.utf8))
}

// MARK: - Sala

@Test func decodificaRoom() throws {
    let room = try decodifica(Room.self, """
    {"id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"Sala","sort":0,
     "cover_charge_cents":0,"is_counter":false}
    """)
    #expect(room.name == "Sala")
    #expect(room.sort == 0)
    #expect(room.coverChargeCents == 0)
    #expect(room.isCounter == false)
}

/// Il caso per cui `Room` ha un decoder scritto a mano: contro un database non
/// ancora migrato le due colonne mancano del tutto, e la mappa deve comparire
/// lo stesso invece di fallire per intero.
@Test func decodificaRoomSenzaLeColonneDelleMigrazioniSuccessive() throws {
    let room = try decodifica(Room.self, """
    {"id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"Sala","sort":0}
    """)
    #expect(room.coverChargeCents == 0)
    #expect(room.isCounter == false)
}

@Test func decodificaTableStatus() throws {
    let t = try decodifica(TableStatus.self, """
    {"table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "room_id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"4","seats":4,
     "pos_x":160,"pos_y":170,"shape":"square","order_id":null,"covers":null,
     "opened_at":null,"occupied":false,"reserved_at":null,"reserved_name":null,
     "ready_count":0,"is_counter":false}
    """)
    #expect(t.id == t.tableId)
    #expect(t.name == "4")
    #expect(t.seats == 4)
    #expect(t.posX == 160)
    #expect(t.posY == 170)
    #expect(t.shape == "square")
    #expect(t.orderId == nil)
    #expect(t.occupied == false)
    #expect(t.readyCount == 0)
    #expect(t.isCounter == false)
}

@Test func decodificaTableStatusOccupatoSenzaReadyCount() throws {
    let t = try decodifica(TableStatus.self, """
    {"table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "room_id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"12","seats":4,
     "pos_x":10,"pos_y":20,"shape":"round",
     "order_id":"3fef3958-8d71-4712-ba2b-432c399a4966","covers":3,
     "opened_at":"2026-08-06T07:42:17.973964+00:00","occupied":true,
     "reserved_at":"2026-08-06T19:30:00+00:00","reserved_name":"Rossi"}
    """)
    #expect(t.occupied == true)
    #expect(t.covers == 3)
    #expect(t.openedAt != nil)
    #expect(t.reservedName == "Rossi")
    #expect(t.readyCount == 0)   // colonna assente -> zero, non errore
    #expect(t.isCounter == false)
}

// MARK: - Menù

@Test func decodificaMenuItem() throws {
    let item = try decodifica(MenuItem.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "category_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Tagliere",
     "price_cents":1400,"vat_rate":10.0,"department":"cucina",
     "variants":[{"name":"Porzione doppia","price_delta_cents":500}],
     "allergens":["glutine","latte"],"sold_out":false,"sort":1,"sold_out_at":null}
    """)
    #expect(item.name == "Tagliere")
    #expect(item.priceCents == 1400)
    #expect(item.vatRate == 10.0)          // percentuale, MAI frazione
    #expect(item.department == "cucina")
    #expect(item.variants == [MenuItem.Variant(name: "Porzione doppia", priceDeltaCents: 500)])
    #expect(item.allergens == [.glutine, .latte])
    #expect(item.soldOut == false)
    #expect(item.soldOutAt == nil)
    #expect(item.sort == 1)
}

@Test func decodificaMenuCategory() throws {
    let c = try decodifica(MenuCategory.self, """
    {"id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Antipasti","sort":0}
    """)
    #expect(c.name == "Antipasti")
    #expect(c.sort == 0)
}

// MARK: - Ordini

@Test func decodificaOrder() throws {
    let o = try decodifica(Order.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","channel":"sala",
     "covers":4,"cover_charge_cents":200,
     "waiter_id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04",
     "price_list_id":null,"status":"aperto","settled_customer_id":null,
     "opened_at":"2026-08-06T07:42:17.973964+00:00","closed_at":null}
    """)
    #expect(o.channel == .sala)
    #expect(o.covers == 4)
    #expect(o.coverChargeCents == 200)
    #expect(o.priceListId == nil)
    #expect(o.status == .aperto)
    #expect(o.settledCustomerId == nil)
    #expect(o.closedAt == nil)
}

@Test func decodificaOrderSenzaCoverChargeNéPriceList() throws {
    let o = try decodifica(Order.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","table_id":null,
     "channel":"asporto","covers":0,"waiter_id":null,"status":"chiuso",
     "opened_at":"2026-08-06T07:42:17+00:00",
     "closed_at":"2026-08-06T08:10:00+00:00"}
    """)
    #expect(o.coverChargeCents == 0)   // colonna assente -> zero
    #expect(o.priceListId == nil)
    #expect(o.channel == .asporto)
    #expect(o.closedAt != nil)
}

@Test func decodificaOrderLine() throws {
    let l = try decodifica(OrderLine.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd",
     "item_name":"Margherita","unit_price_cents":800,"department":"pizzeria",
     "vat_rate":10.0,"quantity":2,
     "variants":[{"name":"Senza basilico","price_delta_cents":0}],
     "note":"ben cotta","course":1,"status":"inviata",
     "created_at":"2026-08-06T07:42:17.973964+00:00","parent_line_id":null}
    """)
    #expect(l.itemName == "Margherita")
    #expect(l.unitPriceCents == 800)
    #expect(l.vatRate == 10.0)
    #expect(l.quantity == 2)
    #expect(l.variants.first?.priceDeltaCents == 0)
    #expect(l.note == "ben cotta")
    #expect(l.course == 1)
    #expect(l.status == .inviata)
    #expect(l.parentLineId == nil)
}

@Test func decodificaKitchenLine() throws {
    let k = try decodifica(KitchenLine.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","item_name":"Diavola",
     "quantity":1,"variants":[],"note":null,"department":"pizzeria","course":2,
     "status":"in_preparazione","created_at":"2026-08-06T07:42:17.973964+00:00",
     "channel":"sala","order_opened_at":"2026-08-06T07:40:00+00:00",
     "table_name":"12","parent_line_id":null}
    """)
    #expect(k.itemName == "Diavola")
    #expect(k.status == .inPreparazione)   // rawValue "in_preparazione"
    #expect(k.channel == .sala)
    #expect(k.tableName == "12")
    #expect(k.course == 2)
}

@Test func decodificaPayment() throws {
    let p = try decodifica(Payment.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","method":"buono_pasto",
     "amount_cents":1250,"pos_reference":null,"fiscal_document":"0001-0042",
     "customer_id":null,"staff_id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04",
     "created_at":"2026-08-06T07:42:17.973964+00:00"}
    """)
    #expect(p.method == .buonoPasto)       // rawValue "buono_pasto"
    #expect(p.amountCents == 1250)
    #expect(p.posReference == nil)
    #expect(p.fiscalDocument == "0001-0042")
}

// MARK: - Fiscale

@Test func decodificaFiscalDocument() throws {
    let d = try decodifica(FiscalDocument.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","kind":"saldo_sospeso",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","parent_document_id":null,
     "doc_number":"0001-0042","doc_date":"2026-08-05","total_cents":4500,
     "transmission_status":"ok","transmission_detail":null,
     "created_at":"2026-08-06T07:42:17.973964+00:00"}
    """)
    #expect(d.kind == .saldoSospeso)       // rawValue "saldo_sospeso"
    #expect(d.docNumber == "0001-0042")
    #expect(d.totalCents == 4500)
    #expect(d.transmissionStatus == .ok)
    // La giornata fiscale è quella di Roma: 2026-08-05 a Roma (CEST, UTC+2)
    // è il 2026-08-04 alle 22:00 UTC. La costante è verificata, non quella del
    // piano, che valeva il 2025-08-05.
    #expect(d.docDate == Date(timeIntervalSince1970: 1_785_880_800))
    #expect(FiscalDocument.day(d.docDate) == "2026-08-05")
}

// MARK: - Magazzino

@Test func decodificaProductStock() throws {
    let p = try decodifica(ProductStock.self, """
    {"product_id":"8e38be93-6acf-45ef-9f7c-ae50e91f5d94","name":"Farina",
     "barcode":"8001234567890","unit":"kg","min_stock":5,"giacenza":10}
    """)
    #expect(p.id.uuidString.lowercased() == "8e38be93-6acf-45ef-9f7c-ae50e91f5d94")
    #expect(p.name == "Farina")
    #expect(p.barcode == "8001234567890")
    #expect(p.minStock == 5)
    #expect(p.giacenza == 10)
}

@Test func decodificaShoppingItem() throws {
    let s = try decodifica(ShoppingItem.self, """
    {"product_id":"c6b1f63e-47e3-41fc-91ed-6aa7d3a74809","name":"Pomodoro",
     "unit":"kg","min_stock":3,"giacenza":0}
    """)
    #expect(s.id.uuidString.lowercased() == "c6b1f63e-47e3-41fc-91ed-6aa7d3a74809")
    #expect(s.manca == 3)
}

@Test func decodificaExpiringLot() throws {
    let l = try decodifica(ExpiringLot.self, """
    {"id":"8a9910b3-75a4-427c-9f6a-032d6b9d89f2",
     "product_id":"8e38be93-6acf-45ef-9f7c-ae50e91f5d94","name":"Farina",
     "quantity":10,"lot":null,"expiry":"2026-08-26"}
    """)
    #expect(l.name == "Farina")
    #expect(l.lot == nil)
    // La scadenza si legge a mezzanotte UTC, lo stesso fuso con cui si scrive.
    // Costante verificata, non quella del piano, che valeva il 2025-08-26.
    #expect(l.expiry == Date(timeIntervalSince1970: 1_787_702_400))
}

// MARK: - Loyalty

@Test func decodificaCustomerPoints() throws {
    let c = try decodifica(CustomerPoints.self, """
    {"customer_id":"0ca608d7-9133-48b7-a657-8a050c398295","name":"Cliente Dev",
     "card_code":"TESSERA-DEV-1","contact":"cliente@dev.local","punti":0}
    """)
    #expect(c.id.uuidString.lowercased() == "0ca608d7-9133-48b7-a657-8a050c398295")
    #expect(c.cardCode == "TESSERA-DEV-1")
    #expect(c.punti == 0)
}

@Test func decodificaCustomerOpenBalance() throws {
    let b = try decodifica(CustomerOpenBalance.self, """
    {"customer_id":"0ca608d7-9133-48b7-a657-8a050c398295","name":"Cliente Dev",
     "card_code":"TESSERA-DEV-1","charged_cents":4500,"paid_cents":1000,
     "balance_cents":3500,"oldest_at":"2026-08-01T12:00:00+00:00",
     "orders_count":2}
    """)
    #expect(b.balanceCents == 3500)
    #expect(b.ordersCount == 2)
    #expect(b.oldestAt != nil)
}

@Test func decodificaLoyaltySettings() throws {
    let s = try decodifica(LoyaltySettings.self, """
    {"cents_per_point":100,"point_value_cents":5}
    """)
    #expect(s.centsPerPoint == 100)
    #expect(s.pointValueCents == 5)
}

// MARK: - Prenotazioni

@Test func decodificaReservation() throws {
    let r = try decodifica(Reservation.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","customer_name":"Rossi",
     "phone":"333 1234567","starts_at":"2026-08-06T19:30:00+00:00",
     "ends_at":"2026-08-06T21:30:00+00:00","covers":4,
     "table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","table_name":"12",
     "status":"no_show","note":null,"customer_id":null,"order_id":null,
     "external_source":"thefork"}
    """)
    #expect(r.customerName == "Rossi")
    #expect(r.status == .noShow)           // rawValue "no_show"
    #expect(r.status.occupiesSlot == false)
    #expect(r.tableName == "12")
    #expect(r.externalSource == "thefork")
}

// MARK: - Postazioni, personale, dispositivi

/// Il payload vero di `stations` porta anche `sound_enabled`, `haptics_enabled`
/// e `sound_volume` (migrazione `00027`).
///
/// Quando questo contratto è stato scritto `Station` non le dichiarava, e il
/// test pretendeva solo che le chiavi in più non facessero fallire la lettura.
/// Il Piano 11 le ha aggiunte al modello: l'asserzione si **allarga** — ora
/// pretende anche che arrivino ai campi giusti — invece di restare a metà.
@Test func decodificaStationConLeImpostazioniDiAvviso() throws {
    let s = try decodifica(Station.self, """
    {"id":"4c8787e5-fd4e-4ff7-8073-c6b7512ad289","name":"Cassa dev",
     "role":"cassa","department":null,
     "auth_user_id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04",
     "created_at":"2026-08-06T07:42:17.973964+00:00",
     "sound_enabled":true,"haptics_enabled":true,"sound_volume":80}
    """)
    #expect(s.role == .cassa)
    #expect(s.name == "Cassa dev")
    #expect(s.department == nil)
    #expect(s.authUserId != nil)
    #expect(s.soundEnabled)
    #expect(s.hapticsEnabled)
    #expect(s.soundVolume == 80)
}

/// Contro un database non ancora migrato le tre colonne mancano del tutto, e la
/// postazione deve partire lo stesso — con i default della colonna, che **non**
/// sono i valori neutri: suono acceso e volume 80, non spento e zero.
@Test func decodificaStationSenzaLeImpostazioniDiAvviso() throws {
    let s = try decodifica(Station.self, """
    {"id":"4c8787e5-fd4e-4ff7-8073-c6b7512ad289","name":"Cassa dev",
     "role":"cassa","department":null,"auth_user_id":null,
     "created_at":"2026-08-06T07:42:17.973964+00:00"}
    """)
    #expect(s.soundEnabled)
    #expect(s.hapticsEnabled)
    #expect(s.soundVolume == 80)
}

@Test func decodificaStaff() throws {
    let s = try decodifica(Staff.self, """
    {"id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04","name":"Mario",
     "permissions":["cassa","prezzo_libero"],"active":true}
    """)
    #expect(s.permissions == ["cassa", "prezzo_libero"])
    #expect(s.active)
}

@Test func deviceRecordConvertsToDomainConfiguration() throws {
    let record = try decodifica(DeviceRecord.self, """
    {"id":"45811c19-2aa2-4d4d-8edb-57605e058a40","name":"Stampante cucina",
     "kind":"receipt_printer","driver":"epson_epos","host":"192.168.1.51",
     "department":"cucina","active":true}
    """)

    #expect(record.domain.name == "Stampante cucina")
    #expect(record.domain.active)
}

// Le risposte della funzione `pagamenti`, come le stampa `check_pagamenti_online.sh`.
@Test func onlinePaymentRecordSpeaksTheFunctionsLanguage() throws {
    let avviato = try decodifica(OnlinePaymentRecord.self, """
    {"stato":"in_corso","qr":"S6Y-PAY--1","iniziato":"2026-12-22T12:55:28.742446+00:00"}
    """)
    #expect(avviato.domain?.state == .inCorso)
    #expect(avviato.domain?.qrText == "S6Y-PAY--1")
    #expect(avviato.domain?.startedAt != nil)

    let approvato = try decodifica(OnlinePaymentRecord.self, """
    {"stato":"approvato","riferimento":"TX1000","iniziato":"2026-12-22T12:55:28.742446+00:00","importo":1000}
    """)
    #expect(approvato.domain?.reference == "TX1000")

    #expect(try decodifica(OnlinePaymentRecord.self, #"{"stato":null}"#).domain == nil)
}

@Test func functionFailuresKeepTheirMeaning() {
    func traduci(_ codice: Int, _ corpo: String) -> EMCoreError {
        SupabaseFailureTranslation.functionFailure(
            status: codice, body: Data(corpo.utf8), operation: "payments.lettori")
    }
    #expect(traduci(401, "{}") == .unauthenticated)
    #expect(traduci(403, "{}") == .forbidden)
    #expect(traduci(409, #"{"error":"manca SUMUP_API_KEY"}"#)
        == .validation(ValidationFailure(diagnosticCode: "manca SUMUP_API_KEY")))
    #expect(traduci(500, "<html>") == .backend(
        BackendFailure(operation: "payments.lettori", diagnosticCode: "HTTP 500")))
}

// MARK: - Listini e menù composti

@Test func decodificaPriceList() throws {
    let l = try decodifica(PriceList.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","name":"Pranzo",
     "channel":"sala","active_from":"12:00:00","active_to":"15:00:00",
     "weekdays":[1,2,3,4,5],"is_default":false}
    """)
    #expect(l.name == "Pranzo")
    #expect(l.channel == .sala)
    #expect(l.activeFrom == "12:00:00")
    #expect(l.weekdays == [1, 2, 3, 4, 5])
    #expect(l.isDefault == false)
}

@Test func decodificaPriceListItem() throws {
    let i = try decodifica(PriceListItem.self, """
    {"price_list_id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","price_cents":900}
    """)
    #expect(i.priceCents == 900)
}

@Test func decodificaComboGroup() throws {
    let g = try decodifica(ComboGroup.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Base",
     "min_choices":0,"max_choices":5,"sort":0}
    """)
    #expect(g.minChoices == 0)
    #expect(g.maxChoices == 5)
}

@Test func decodificaComboOption() throws {
    let o = try decodifica(ComboOption.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "group_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd",
     "price_delta_cents":200}
    """)
    #expect(o.priceDeltaCents == 200)
}

// MARK: - Integrazioni

@Test func integrationEventRecordConvertsToDomainEvent() throws {
    let record = try decodifica(IntegrationEventRecord.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","source":"deliverect",
     "external_id":"EXT-901","kind":"order.created",
     "received_at":"2026-08-06T07:42:17.973964+00:00","processed_at":null,
     "error":null}
    """)
    let event = record.domain
    #expect(event.externalId == "EXT-901")
    #expect(event.isPending)
    #expect(!event.isFailed)
}

// MARK: - Codifica (il verso opposto)

/// The vendor payload omits the domain identifier so inserts let the database generate it.
@Test func menuItemPayloadOmitsDomainIdentifier() throws {
    let input = MenuItemInput(id: nil, categoryId: UUID(), name: "Nuovo",
                              priceCents: 500, vatRate: 10, department: "cucina",
                              variants: [], allergens: [], sort: 0)
    let testo = String(
        decoding: try EMJSON.encoder.encode(MenuItemPayload(domain: input)),
        as: UTF8.self
    )
    #expect(!testo.contains("\"id\""))
    #expect(testo.contains("\"category_id\""))
    #expect(testo.contains("\"price_cents\""))
    #expect(testo.contains("\"vat_rate\""))
}

/// `NewOrderLine` senza override di prezzo non deve mandare la chiave: il
/// server attiva il controllo del permesso `prezzo_libero` solo se
/// `price_override_cents` arriva come numero.
@Test func codificaNewOrderLineSenzaOverrideOmetteLaChiave() throws {
    let riga = NewOrderLine(menuItemId: UUID(), quantity: 1)
    let testo = String(decoding: try EMJSON.encoder.encode(riga), as: UTF8.self)
    #expect(!testo.contains("price_override_cents"))
    #expect(!testo.contains("name_override"))
    #expect(testo.contains("\"menu_item_id\""))
}

@Test func codificaNewOrderLineConOverrideMandaLaChiave() throws {
    let riga = NewOrderLine(menuItemId: UUID(), quantity: 1,
                            nameOverride: "Concordato", priceOverrideCents: 700)
    let testo = String(decoding: try EMJSON.encoder.encode(riga), as: UTF8.self)
    #expect(testo.contains("\"price_override_cents\":700"))
    #expect(testo.contains("\"name_override\""))
}

@Test func codificaComboChoice() throws {
    let scelta = ComboChoice(groupId: UUID(), menuItemId: UUID())
    let testo = String(decoding: try EMJSON.encoder.encode(scelta), as: UTF8.self)
    #expect(testo.contains("\"group_id\""))
    #expect(testo.contains("\"menu_item_id\""))
}

// MARK: - L'aliquota IVA

/// Il difetto che `AliquotaIVA` chiude, e che il progetto ha già pagato due
/// volte: la frazione al posto della percentuale fa cadere il piatto sul
/// reparto fiscale di default e lo scontrino esce sbagliato. Non si vede — il
/// conto torna e la stampa parte — e la differenza la trova il commercialista.
@Test func unAliquotaScrittaComeFrazioneVieneRifiutata() {
    #expect(throws: (any Error).self) {
        try decodifica(MenuItem.self, """
        {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
         "category_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Tagliere",
         "price_cents":1400,"vat_rate":0.10,"department":"cucina",
         "variants":[],"allergens":[],"sold_out":false,"sort":1}
        """)
    }
}

/// Le aliquote vere passano tutte, zero compreso: le operazioni esenti esistono.
@Test func leAliquoteItalianePassano() throws {
    for aliquota in ["0", "4.0", "5.0", "10.0", "22.0"] {
        let item = try decodifica(MenuItem.self, """
        {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
         "category_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Tagliere",
         "price_cents":1400,"vat_rate":\(aliquota),"department":"cucina",
         "variants":[],"allergens":[],"sold_out":false,"sort":1}
        """)
        #expect(item.vatRate == Double(aliquota))
    }
}

// MARK: - Portate e varianti obbligatorie (00045, 00046)

@Test func decodificaMenuItemConGruppiDiVarianti() throws {
    let item = try decodifica(MenuItem.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "category_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Tagliata",
     "price_cents":2000,"vat_rate":10.0,"department":"cucina",
     "variants":[{"name":"Al sangue","price_delta_cents":0,"group":"Cottura"},
                 {"name":"Senza sale","price_delta_cents":0}],
     "variant_groups":[{"name":"Cottura","min_choices":1,"max_choices":1}],
     "allergens":[],"sold_out":false,"sold_out_at":null,"sort":0}
    """)
    #expect(item.variantGroups == [.init(name: "Cottura", minChoices: 1, maxChoices: 1)])
    #expect(item.variants.map(\.group) == ["Cottura", nil])
}

/// Il server confronta le chiavi una per una: una scelta senza varianti non deve
/// portare il campo, e una variante libera non deve portare un gruppo nullo.
@Test func leScelteSenzaVariantiNonPortanoIlCampo() throws {
    let id = UUID()
    func chiavi(_ choice: ComboChoice) throws -> Set<String> {
        let json = try JSONSerialization.jsonObject(with: EMJSON.encoder.encode(choice))
        return Set(try #require(json as? [String: Any]).keys)
    }
    #expect(try chiavi(ComboChoice(groupId: id, menuItemId: id)) == ["group_id", "menu_item_id"])
    #expect(try chiavi(ComboChoice(
        groupId: id, menuItemId: id, variants: [.init(name: "Media", priceDeltaCents: 0)]
    )) == ["group_id", "menu_item_id", "variants"])
}
