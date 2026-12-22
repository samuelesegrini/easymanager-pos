internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// Operazioni sugli ordini: apertura, invio righe e chiusura.
///
/// Le operazioni di scrittura passano da RPC lato server (`open_order`,
/// `submit_order`) così la logica di consistenza vive nel database. L'invio è
/// idempotente per `submissionId`: rispedire la stessa submission non crea una
/// seconda comanda — è la difesa contro le risposte perse su rete instabile.
struct SupabaseOrders: OrdersBackend {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) {
        self.client = client
    }

    /// Apre un nuovo ordine su un tavolo.
    /// - Parameters:
    ///   - tableId: Il tavolo da aprire.
    ///   - covers: Il numero di coperti.
    ///   - waiterId: Il membro del personale che apre il conto, se noto.
    /// - Returns: L'identificativo del nuovo ``Order``.
    /// - Throws: Un errore di rete o dell'RPC se l'apertura fallisce.
    func openOrder(
        tableId: UUID,
        covers: Int,
        waiterId: UUID?
    ) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "orders.openOrder",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("open_order", params: RPCParams.postgres([
                "table_id": tableId,
                "covers": covers,
                "waiter_id": waiterId,
            ])).execute().value
        }
    }

    /// Invia le righe di una comanda al server, in modo idempotente.
    ///
    /// La `submissionId` identifica il tentativo: se la risposta si perde e la
    /// sala reinvia con lo stesso identificativo, il server riconosce il
    /// duplicato e non crea una seconda comanda. Le righe tornano nella loro
    /// forma autorevole (con id, prezzi e stato assegnati dal database).
    /// - Parameters:
    ///   - submissionId: L'identità stabile del tentativo di invio.
    ///   - tableId: Il tavolo servito.
    ///   - covers: Il numero di coperti.
    ///   - waiterId: Il membro del personale che invia, se noto.
    ///   - lines: Le righe da salvare (``NewOrderLine``).
    /// - Returns: Le ``OrderLine`` autorevoli create dal server.
    /// - Throws: Un errore di rete o dell'RPC se l'invio fallisce.
    func submitOrder(
        submissionId: UUID,
        tableId: UUID,
        covers: Int,
        waiterId: UUID?,
        lines: [NewOrderLine]
    ) async throws(EMCoreError) -> [OrderLine] {
        try await SupabaseFailureTranslation.call(
            operation: "orders.submitOrder",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("submit_order", params: RPCParams.postgres([
                "submission_id": submissionId,
                "table_id": tableId,
                "covers": covers,
                "waiter_id": waiterId,
                "lines": lines,
            ])).execute().value
        }
    }

    /// Un ordine per intero: canale, coperti e **coperto congelato**.
    ///
    /// La cassa non può fermarsi alle righe: il dovuto che il server pretende in
    /// `record_payment` è righe **più** `covers × cover_charge_cents`. Senza
    /// questa lettura il conto a schermo resterebbe corto del coperto, l'ordine
    /// non si chiuderebbe e il tavolo resterebbe occupato per sempre.
    ///
    /// Solo lettura: il `select` su `orders` è concesso a `authenticated` dal
    /// `00003` (policy `read_orders`), nessun permesso nuovo.
    /// - Parameter id: L'ordine da leggere.
    /// - Returns: L'``Order`` come sta sul database.
    /// - Throws: Un errore di rete o di decodifica, o l'errore `PGRST116` se
    ///   l'ordine non esiste.
    func order(id: UUID) async throws(EMCoreError) -> Order {
        try await SupabaseFailureTranslation.read(client: client, operation: "orders.order") {
            try await client.query("orders").select()
                .eq("id", value: id).single().execute().value
        }
    }

    /// Le righe di un ordine, ordinate per portata e istante di creazione.
    /// - Parameter orderId: L'ordine di cui leggere le righe.
    /// - Returns: Le ``OrderLine`` dell'ordine.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func lines(orderId: UUID) async throws(EMCoreError) -> [OrderLine] {
        try await SupabaseFailureTranslation.read(client: client, operation: "orders.lines") {
            let state = signposter.beginInterval("load order lines", id: signposter.makeSignpostID())
            defer { signposter.endInterval("load order lines", state) }
            return try await client.query("order_lines").select()
                .eq("order_id", value: orderId)
                .order("course").order("created_at").execute().value
        }
    }

    func bill(orderID: UUID) async throws(EMCoreError) -> OrderBill {
        async let orderResult = captureEMCoreResult {
            () async throws(EMCoreError) -> Order in
            try await order(id: orderID)
        }
        async let linesResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [OrderLine] in
            try await lines(orderId: orderID)
        }
        return try await OrderBill(
            order: orderResult.get(),
            lines: linesResult.get()
        )
    }

    /// Le righe vive di un reparto, per il Kitchen Display: ordini aperti, righe
    /// non ancora servite, dalla più vecchia (la prima da evadere) in giù.
    /// - Parameter department: Il reparto della postazione (es. `"cucina"`, `"pizzeria"`).
    /// - Returns: Le ``KitchenLine`` del reparto, ordinate per creazione.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func activeKitchenLines(
        department: String
    ) async throws(EMCoreError) -> [KitchenLine] {
        try await SupabaseFailureTranslation.read(client: client, operation: "orders.activeKitchenLines") {
            try await client.query("kitchen_lines").select()
                .eq("department", value: department)
                .order("created_at")
                .execute().value
        }
    }

    /// Avanza lo stato di una riga con un tap al passe. Aggiorna solo `status`,
    /// l'unico campo che la cucina può toccare (RLS `staff_update_line_status`).
    /// - Parameters:
    ///   - id: La riga da avanzare.
    ///   - status: Il nuovo stato.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    func advanceLine(
        _ id: UUID,
        to status: OrderLineStatus
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "orders.advanceLine",
            disposition: .mayHaveCommitted
        ) {
            struct Patch: Encodable { let status: String }
            _ = try await client.query("order_lines")
                .update(Patch(status: status.rawValue))
                .eq("id", value: id).execute()
        }
    }

    /// Riporta una riga allo stato di prima, solo se è ancora in quello che la
    /// postazione stava guardando.
    /// - Returns: `false` se nel frattempo la riga è cambiata, e non si è scritto.
    func revertLine(
        _ id: UUID,
        from current: OrderLineStatus,
        to previous: OrderLineStatus
    ) async throws(EMCoreError) -> Bool {
        try await SupabaseFailureTranslation.call(
            operation: "orders.revertLine",
            disposition: .mayHaveCommitted
        ) {
            struct Patch: Encodable { let status: String }
            struct Touched: Decodable { let id: UUID }
            let touched: [Touched] = try await client.query("order_lines")
                .update(Patch(status: previous.rawValue))
                .eq("id", value: id)
                .eq("status", value: current.rawValue)
                .select("id").execute().value
            return !touched.isEmpty
        }
    }

    /// L'incasso di oggi in centesimi: la somma delle righe degli ordini chiusi
    /// nella giornata locale.
    ///
    /// Delega all'RPC `revenue_today`, così "oggi" e il fuso restano una decisione
    /// del database (vedi la migrazione `00005_revenue.sql`).
    /// - Parameter timeZone: Il fuso con cui delimitare la giornata (default `Europe/Rome`).
    /// - Returns: L'incasso in centesimi interi; `0` se non c'è ancora nulla di chiuso.
    /// - Throws: Un errore di rete o dell'RPC se la query fallisce.
    func todayRevenueCents(
        timeZone: String = "Europe/Rome"
    ) async throws(EMCoreError) -> Int {
        try await SupabaseFailureTranslation.read(client: client, operation: "orders.todayRevenueCents") {
            try await client.rpc("revenue_today", params: RPCParams.postgres([
                "tz": timeZone,
            ]))
                .execute().value
        }
    }

    /// Annulla un conto aperto: le righe restano nello storico, il tavolo (o lo
    /// slot di banco) torna libero.
    ///
    /// È lo «svuota scontrino» del banco. Non cancella niente: le righe sono già
    /// passate in cucina e nel magazzino. Un conto con incassi registrati **non**
    /// si annulla — il server risponde `23514` — perché quello è un reso, che è
    /// un documento fiscale.
    /// - Parameter orderId: L'ordine da annullare.
    /// - Throws: Un errore di rete o dell'RPC (`42501` da un ruolo non
    ///   autorizzato, `23514` se il conto non è aperto o ha già incassi).
    func cancelOrder(_ orderId: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "orders.cancelOrder",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("cancel_order", params: RPCParams.postgres([
                "order_id": orderId,
            ]))
                .execute()
        }
    }

    /// Storna `quantity` pezzi di una riga (RPC `void_order_line`).
    /// - Throws: `42501` senza turno o permesso, `23514` se il conto che resta
    ///   non copre lo sconto o quanto è già stato incassato.
    func voidLine(
        _ lineId: UUID, quantity: Int, reason: String
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "orders.voidLine",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("void_order_line", params: RPCParams.postgres([
                "line_id": lineId,
                "quantity": quantity,
                "reason": reason,
            ])).execute()
        }
    }

    /// Sposta o unisce un conto (RPC `move_order`).
    func moveOrder(
        _ orderId: UUID, toTable tableId: UUID, merging: Bool
    ) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "orders.moveOrder",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("move_order", params: RPCParams.postgres([
                "order_id": orderId,
                "table_id": tableId,
                "merge": merging,
            ])).execute().value
        }
    }

    /// Cambia a mano il listino di un ordine aperto.
    ///
    /// Vale **da qui in avanti**: le righe già inviate hanno il prezzo congelato
    /// e non si riprezzano. Il server pretende il permesso `prezzo_libero` su
    /// `staffId` e risponde `42501` a chi non ce l'ha — cambiare listino è una
    /// decisione sul denaro, e non la prende il client.
    /// - Parameters:
    ///   - orderId: L'ordine da riprezzare da qui in avanti.
    ///   - priceListId: Il nuovo listino, o `nil` per tornare ai prezzi di menù.
    ///   - staffId: Chi lo sta decidendo.
    /// - Throws: Un errore di rete o dell'RPC (`42501` senza permesso, `23514`
    ///   se l'ordine non è aperto).
    func setPriceList(
        orderId: UUID,
        priceListId: UUID?,
        staffId: UUID?
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "orders.setPriceList",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("set_order_price_list", params: RPCParams.postgres([
                "order_id": orderId,
                "price_list_id": priceListId,
                "staff_id": staffId,
            ])).execute()
        }
    }

    func setChannel(orderId: UUID, channel: OrderChannel) async throws(EMCoreError) -> UUID? {
        try await SupabaseFailureTranslation.call(
            operation: "orders.setChannel",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("set_order_channel", params: RPCParams.postgres([
                "order_id": orderId,
                "channel": channel.rawValue,
            ])).execute().value
        }
    }

    /// Chiama `request_bill` (`00042`).
    func requestBill(orderId: UUID) async throws(EMCoreError) -> Date {
        try await SupabaseFailureTranslation.call(
            operation: "orders.requestBill",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("request_bill", params: RPCParams.postgres([
                "order_id": orderId,
            ])).execute().value
        }
    }

    /// Chiama `fire_course` (`00046`).
    func fireCourse(orderId: UUID, course: Int) async throws(EMCoreError) -> [OrderLine] {
        try await SupabaseFailureTranslation.call(
            operation: "orders.fireCourse",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("fire_course", params: RPCParams.postgres([
                "order_id": orderId,
                "course": course,
            ])).execute().value
        }
    }
}

extension Orders {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseOrders(client: client))
    }
}
