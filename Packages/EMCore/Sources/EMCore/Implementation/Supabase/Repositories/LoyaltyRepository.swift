internal import EMCoreDomain
import Foundation
import Supabase

/// L'accesso ai clienti loyalty: ricerca per tessera, saldo, riscatto.
///
/// I punti maturano da soli a ogni incasso con un cliente agganciato (trigger sul
/// database): qui non c'è un metodo per accreditarli, e non deve esserci — se
/// l'accredito dipendesse da una chiamata dell'app, un incasso da un'altra strada
/// non darebbe punti.
struct SupabaseLoyalty: LoyaltyBackend {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Tutti i clienti col saldo, in ordine di nome.
    func overview() async throws(EMCoreError) -> LoyaltyOverview {
        async let customersResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [CustomerPoints] in
            try await customers()
        }
        async let settingsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> LoyaltySettings in
            try await settings()
        }
        async let balancesResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [CustomerOpenBalance] in
            try await openBalances()
        }

        let capturedBalances = await balancesResult
        return try await LoyaltyOverview(
            customers: customersResult.get(),
            settings: settingsResult.get(),
            openBalances: (try? capturedBalances.get()) ?? []
        )
    }

    func customers() async throws(EMCoreError) -> [CustomerPoints] {
        try await SupabaseFailureTranslation.read(client: client, operation: "loyalty.customers") {
            try await client.query("customer_points").select().order("name").execute().value
        }
    }

    /// Il cliente con questo codice tessera, se esiste.
    /// - Parameter code: Il codice letto dalla fotocamera o digitato.
    /// - Returns: Il ``CustomerPoints``, o `nil` se la tessera non è censita.
    func byCard(_ code: String) async throws(EMCoreError) -> CustomerPoints? {
        try await SupabaseFailureTranslation.read(client: client, operation: "loyalty.byCard") {
            let rows: [CustomerPoints] = try await client.query("customer_points").select()
                .eq("card_code", value: code).limit(1).execute().value
            return rows.first
        }
    }

    /// Il cliente per identificativo, per ricaricare il saldo dopo un movimento.
    func byId(_ id: UUID) async throws(EMCoreError) -> CustomerPoints? {
        try await SupabaseFailureTranslation.read(client: client, operation: "loyalty.byId") {
            let rows: [CustomerPoints] = try await client.query("customer_points").select()
                .eq("customer_id", value: id).limit(1).execute().value
            return rows.first
        }
    }

    /// Le regole punti configurate.
    /// Cambia le regole punti.
    ///
    /// La 00010 diceva già che «il titolare le cambia **senza una release**»,
    /// ma la scrittura non esisteva da nessuna parte: la promessa del commento
    /// non era mantenuta. La riga è unica (primary key booleana), quindi si
    /// aggiorna senza `where`.
    /// - Parameters:
    ///   - centsPerPoint: Quanti centesimi di spesa valgono un punto.
    ///   - pointValueCents: Quanto vale un punto in sconto.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin.
    func saveSettings(centsPerPoint: Int, pointValueCents: Int) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "loyalty.saveSettings",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("loyalty_settings")
                .update(RPCParams([
                    "cents_per_point": centsPerPoint,
                    "point_value_cents": pointValueCents,
                ]))
                .eq("id", value: true).execute()
        }
    }

    func settings() async throws(EMCoreError) -> LoyaltySettings {
        try await SupabaseFailureTranslation.read(client: client, operation: "loyalty.settings") {
            let rows: [LoyaltySettings] = try await client.query("loyalty_settings")
                .select("cents_per_point,point_value_cents").limit(1).execute().value
            return rows.first ?? .standard
        }
    }

    /// Crea un cliente (tessera opzionale).
    /// - Returns: L'identificativo del nuovo cliente.
    /// - Throws: Un errore di rete, o il conflitto se la tessera è già assegnata.
    @discardableResult
    func createCustomer(name: String, contact: String?, cardCode: String?) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "loyalty.createCustomer",
            disposition: .mayHaveCommitted
        ) {
            struct Created: Decodable { let id: UUID }
            let created: Created = try await client.query("customers")
                .insert(RPCParams([
                    "name": name,
                    "contact": contact,
                    "card_code": cardCode,
                ]))
                .select("id").single().execute().value
            return created.id
        }
    }

    /// Riscatta punti; ritorna lo sconto maturato **in centesimi**.
    ///
    /// Se i punti non bastano il database rifiuta: non si sconta a vuoto.
    /// - Throws: L'errore dell'RPC (saldo insufficiente, ruolo non abilitato).
    func redeem(customerId: UUID, points: Int) async throws(EMCoreError) -> Int {
        try await SupabaseFailureTranslation.call(
            operation: "loyalty.redeem",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("redeem_points", params: RPCParams.postgres([
                "customer_id": customerId,
                "points": points,
            ])).execute().value
        }
    }

    /// Riscatta punti **e** registra lo sconto sul conto, in una transazione sola.
    ///
    /// Da preferire a ``redeem(customerId:points:)`` ogni volta che c'è un ordine
    /// su cui registrare lo sconto. Le due chiamate separate lasciano una finestra
    /// in cui i punti sono già scalati e il pagamento no: lì dentro una caduta di
    /// rete costa al cliente i punti senza dargli lo sconto, e il conto — rimasto
    /// intero — non lo segnala a nessuno.
    ///
    /// `redeem_points_as_payment` chiama al proprio interno `record_payment`,
    /// quindi vale anche qui il lock sull'ordine e la chiusura del conto a saldo
    /// raggiunto.
    /// - Parameters:
    ///   - customerId: Il cliente che riscatta.
    ///   - orderId: Il conto su cui registrare lo sconto.
    ///   - points: Quanti punti scalare.
    ///   - staffId: Chi sta alla cassa, timbrato sul pagamento.
    /// - Returns: Lo sconto registrato, in centesimi.
    /// - Throws: L'errore dell'RPC (saldo insufficiente, ordine non aperto,
    ///   ruolo non abilitato).
    func redeemAsPayment(
        customerId: UUID,
        orderId: UUID,
        points: Int,
        staffId: UUID?
    ) async throws(EMCoreError) -> Int {
        try await SupabaseFailureTranslation.call(
            operation: "loyalty.redeemAsPayment",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("redeem_points_as_payment", params: RPCParams.postgres([
                "customer_id": customerId,
                "order_id": orderId,
                "points": points,
                "staff_id": staffId,
            ])).execute().value
        }
    }

    /// I clienti che hanno conti da saldare, dal debito più alto.
    ///
    /// Chi non deve niente non c'è: la vista `customer_open_balance` lo esclude,
    /// quindi un elenco vuoto vuol dire davvero «nessuno deve niente».
    /// - Throws: Un errore di rete o di decodifica.
    func openBalances() async throws(EMCoreError) -> [CustomerOpenBalance] {
        try await SupabaseFailureTranslation.read(client: client, operation: "loyalty.openBalances") {
            try await client.query("customer_open_balance").select()
                .order("balance_cents", ascending: false).execute().value
        }
    }

    /// I conti che un cliente ha lasciato in sospeso, dal più vecchio.
    /// - Parameter customerId: Il cliente di cui leggere i sospesi.
    /// - Throws: Un errore di rete o di decodifica.
    func suspendedOrders(customerId: UUID) async throws(EMCoreError) -> [Order] {
        try await SupabaseFailureTranslation.read(client: client, operation: "loyalty.suspendedOrders") {
            try await client.query("orders").select()
                .eq("settled_customer_id", value: customerId)
                .eq("status", value: "chiuso")
                .order("closed_at").execute().value
        }
    }

    func exportCustomer(id: UUID) async throws(EMCoreError) -> String {
        // Non è una lettura: lascia una riga nel registro, e ripeterla da soli
        // dopo un errore di rete ne lascerebbe due.
        try await SupabaseFailureTranslation.call(
            operation: "loyalty.exportCustomer",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("export_customer", params: RPCParams.postgres([
                "customer_id": id,
            ])).execute().value
        }
    }

    func eraseCustomer(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "loyalty.eraseCustomer",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("erase_customer", params: RPCParams.postgres([
                "customer_id": id,
            ])).execute()
        }
    }

    func card(customerId: UUID) async throws(EMCoreError) -> CustomerCard? {
        try await SupabaseFailureTranslation.read(client: client, operation: "loyalty.card") {
            let rows: [CustomerCard] = try await client.rpc("customer_card", params: RPCParams.postgres([
                "customer_id": customerId,
            ])).execute().value
            return rows.first
        }
    }

    func saveProfile(
        customerId: UUID, note: String, tags: [String], allergies: String, consent: Bool
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "loyalty.saveProfile",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("save_customer_profile", params: RPCParams.postgres([
                "customer_id": customerId,
                "note": note,
                "tags": tags,
                "allergies": allergies,
                "consent": consent,
            ])).execute()
        }
    }
}

extension Loyalty {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseLoyalty(client: client))
    }
}
