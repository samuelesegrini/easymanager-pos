import Foundation
import Supabase

/// L'accesso agli ordini su Supabase: apertura, invio righe, chiusura.
///
/// Le operazioni di scrittura passano da RPC lato server (`open_order`,
/// `submit_order`) così la logica di consistenza vive nel database. L'invio è
/// idempotente per `submissionId`: rispedire la stessa submission non crea una
/// seconda comanda — è la difesa contro le risposte perse su rete instabile.
public struct OrderRepository: Sendable {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) {
        self.client = client
    }

    /// Apre un nuovo ordine su un tavolo.
    /// - Parameters:
    ///   - tableId: Il tavolo da aprire.
    ///   - covers: Il numero di coperti.
    ///   - waiterId: Il membro del personale che apre il conto, se noto.
    /// - Returns: L'identificativo del nuovo ``Order``.
    /// - Throws: Un errore di rete o dell'RPC se l'apertura fallisce.
    public func openOrder(tableId: UUID, covers: Int, waiterId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_table_id: UUID
            let p_covers: Int
            let p_waiter_id: UUID?

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(p_table_id, forKey: .p_table_id)
                try container.encode(p_covers, forKey: .p_covers)
                try container.encode(p_waiter_id, forKey: .p_waiter_id)
            }

            private enum CodingKeys: String, CodingKey {
                case p_table_id, p_covers, p_waiter_id
            }
        }

        return try await client.rpc(
            "open_order",
            params: Params(p_table_id: tableId, p_covers: covers, p_waiter_id: waiterId)
        ).execute().value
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
    public func submitOrder(
        submissionId: UUID,
        tableId: UUID,
        covers: Int,
        waiterId: UUID?,
        lines: [NewOrderLine]
    ) async throws -> [OrderLine] {
        struct Params: Encodable {
            let p_submission_id: UUID
            let p_table_id: UUID
            let p_covers: Int
            let p_waiter_id: UUID?
            let p_lines: [NewOrderLine]

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(p_submission_id, forKey: .p_submission_id)
                try container.encode(p_table_id, forKey: .p_table_id)
                try container.encode(p_covers, forKey: .p_covers)
                try container.encode(p_waiter_id, forKey: .p_waiter_id)
                try container.encode(p_lines, forKey: .p_lines)
            }

            private enum CodingKeys: String, CodingKey {
                case p_submission_id, p_table_id, p_covers, p_waiter_id, p_lines
            }
        }

        return try await client.rpc(
            "submit_order",
            params: Params(
                p_submission_id: submissionId,
                p_table_id: tableId,
                p_covers: covers,
                p_waiter_id: waiterId,
                p_lines: lines
            )
        ).execute().value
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
    public func order(id: UUID) async throws -> Order {
        try await client.from("orders").select()
            .eq("id", value: id).single().execute().value
    }

    /// Le righe di un ordine, ordinate per portata e istante di creazione.
    /// - Parameter orderId: L'ordine di cui leggere le righe.
    /// - Returns: Le ``OrderLine`` dell'ordine.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func lines(orderId: UUID) async throws -> [OrderLine] {
        let state = signposter.beginInterval("load order lines", id: signposter.makeSignpostID())
        defer { signposter.endInterval("load order lines", state) }
        return try await client.from("order_lines").select()
            .eq("order_id", value: orderId)
            .order("course").order("created_at").execute().value
    }

    /// Le righe vive di un reparto, per il Kitchen Display: ordini aperti, righe
    /// non ancora servite, dalla più vecchia (la prima da evadere) in giù.
    /// - Parameter department: Il reparto della postazione (es. `"cucina"`, `"pizzeria"`).
    /// - Returns: Le ``KitchenLine`` del reparto, ordinate per creazione.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func activeKitchenLines(department: String) async throws -> [KitchenLine] {
        try await client.from("kitchen_lines").select()
            .eq("department", value: department)
            .order("created_at")
            .execute().value
    }

    /// Avanza lo stato di una riga con un tap al passe. Aggiorna solo `status`,
    /// l'unico campo che la cucina può toccare (RLS `staff_update_line_status`).
    /// - Parameters:
    ///   - id: La riga da avanzare.
    ///   - status: Il nuovo stato.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    public func advanceLine(_ id: UUID, to status: OrderLineStatus) async throws {
        struct Patch: Encodable { let status: String }
        _ = try await client.from("order_lines")
            .update(Patch(status: status.rawValue))
            .eq("id", value: id).execute()
    }

    /// Chiude un ordine, marcandolo `chiuso` con l'istante corrente.
    /// - Parameter orderId: L'ordine da chiudere.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    public func closeOrder(_ orderId: UUID) async throws {
        struct Patch: Encodable {
            let status: String
            let closed_at: String
        }

        _ = try await client.from("orders")
            .update(Patch(status: "chiuso", closed_at: ISO8601DateFormatter().string(from: Date())))
            .eq("id", value: orderId).execute()
    }

    /// L'incasso di oggi in centesimi: la somma delle righe degli ordini chiusi
    /// nella giornata locale.
    ///
    /// Delega all'RPC `revenue_today`, così "oggi" e il fuso restano una decisione
    /// del database (vedi la migrazione `00005_revenue.sql`).
    /// - Parameter timeZone: Il fuso con cui delimitare la giornata (default `Europe/Rome`).
    /// - Returns: L'incasso in centesimi interi; `0` se non c'è ancora nulla di chiuso.
    /// - Throws: Un errore di rete o dell'RPC se la query fallisce.
    public func todayRevenueCents(timeZone: String = "Europe/Rome") async throws -> Int {
        struct Params: Encodable { let p_tz: String }
        return try await client.rpc("revenue_today", params: Params(p_tz: timeZone)).execute().value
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
    public func cancelOrder(_ orderId: UUID) async throws {
        struct Params: Encodable { let p_order_id: UUID }
        _ = try await client.rpc("cancel_order", params: Params(p_order_id: orderId)).execute()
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
    public func setPriceList(orderId: UUID, priceListId: UUID?, staffId: UUID?) async throws {
        struct Params: Encodable {
            let p_order_id: UUID
            let p_price_list_id: UUID?
            let p_staff_id: UUID?

            // encode (non encodeIfPresent) così i nil viaggiano come `null` e la
            // RPC riceve sempre tutti e tre i parametri: PostgREST risolve
            // l'overload per arità.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_order_id, forKey: .p_order_id)
                try c.encode(p_price_list_id, forKey: .p_price_list_id)
                try c.encode(p_staff_id, forKey: .p_staff_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_order_id, p_price_list_id, p_staff_id
            }
        }
        _ = try await client.rpc("set_order_price_list", params: Params(
            p_order_id: orderId, p_price_list_id: priceListId,
            p_staff_id: staffId)).execute()
    }
}
