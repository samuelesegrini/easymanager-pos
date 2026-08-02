import Foundation
import Supabase

/// I dati di un piatto in fase di modifica: `id` nullo significa "nuovo".
///
/// Distinto da ``MenuItem``, che è la forma autorevole già salvata (con
/// ``MenuItem/soldOut`` e ``MenuItem/soldOutAt`` che l'editor non tocca — quello
/// resta un affare di `set_sold_out`, non della scheda del piatto).
public struct MenuItemDraft: Codable, Sendable {
    /// `nil` per un piatto nuovo: lasciarlo fuori dal JSON fa generare l'id al
    /// database. Presente per un piatto esistente: seleziona la riga da aggiornare.
    public var id: UUID?
    /// La ``MenuCategory`` a cui appartiene il piatto.
    public var categoryId: UUID
    /// Il nome del piatto.
    public var name: String
    /// Il prezzo base in centesimi interi.
    public var priceCents: Int
    /// L'aliquota IVA in percentuale (per esempio `10.0` per il 10%, non `0.10`).
    public var vatRate: Double
    /// Il reparto di produzione (cucina, bar…), che decide la stampante di comanda.
    public var department: String
    /// Le varianti selezionabili.
    public var variants: [MenuItem.Variant]
    /// Gli allergeni dichiarati, dall'elenco di legge.
    public var allergens: [Allergen]
    /// L'ordine di visualizzazione all'interno della categoria.
    public var sort: Int

    /// Crea una bozza da zero.
    public init(id: UUID?, categoryId: UUID, name: String, priceCents: Int,
                vatRate: Double, department: String, variants: [MenuItem.Variant],
                allergens: [Allergen], sort: Int) {
        self.id = id
        self.categoryId = categoryId
        self.name = name
        self.priceCents = priceCents
        self.vatRate = vatRate
        self.department = department
        self.variants = variants
        self.allergens = allergens
        self.sort = sort
    }

    /// Copia un piatto esistente cambiando solo ciò che serve.
    public init(from item: MenuItem, priceCents: Int? = nil, name: String? = nil) {
        self.id = item.id
        self.categoryId = item.categoryId
        self.name = name ?? item.name
        self.priceCents = priceCents ?? item.priceCents
        self.vatRate = item.vatRate
        self.department = item.department
        self.variants = item.variants
        self.allergens = item.allergens
        self.sort = item.sort
    }

    enum CodingKeys: String, CodingKey {
        case id, name, department, variants, allergens, sort
        case categoryId = "category_id"
        case priceCents = "price_cents"
        case vatRate = "vat_rate"
    }
}

/// L'accesso al menù su Supabase: categorie, piatti e disponibilità.
public struct MenuRepository: Sendable {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) { self.client = client }

    /// Le categorie del menù, ordinate per visualizzazione.
    /// - Returns: Le ``MenuCategory`` ordinate per ``MenuCategory/sort``.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func categories() async throws -> [MenuCategory] {
        let state = signposter.beginInterval("load menu categories", id: signposter.makeSignpostID())
        defer { signposter.endInterval("load menu categories", state) }
        return try await client.from("menu_categories").select()
            .order("sort").execute().value
    }

    /// I piatti del menù, ordinati per visualizzazione.
    /// - Returns: I ``MenuItem`` ordinati per ``MenuItem/sort``.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func items() async throws -> [MenuItem] {
        let state = signposter.beginInterval("load menu items", id: signposter.makeSignpostID())
        defer { signposter.endInterval("load menu items", state) }
        return try await client.from("menu_items").select()
            .order("sort").execute().value
    }

    /// Segna un piatto come esaurito o di nuovo disponibile.
    /// - Parameters:
    ///   - itemId: Il ``MenuItem`` da aggiornare.
    ///   - flag: `true` per esaurito, `false` per disponibile.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    public func setSoldOut(itemId: UUID, _ flag: Bool) async throws {
        struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }
        _ = try await client.rpc("set_sold_out",
            params: P(p_item_id: itemId, p_flag: flag)).execute()
    }

    /// Crea o aggiorna un piatto. Scrive direttamente su `menu_items`: la
    /// policy `admin_write_items` c'è già dal `00001`, serviva solo chi la usasse.
    /// - Parameter draft: La bozza da salvare; `draft.id` nullo crea un piatto nuovo.
    /// - Returns: Il piatto come l'ha salvato il server.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    public func save(_ draft: MenuItemDraft) async throws -> MenuItem {
        if let id = draft.id {
            return try await client.from("menu_items").update(draft)
                .eq("id", value: id).select().single().execute().value
        }
        return try await client.from("menu_items").insert(draft)
            .select().single().execute().value
    }

    /// Cancella un piatto. Fallisce se ci sono righe d'ordine che lo citano —
    /// giusto così: lo storico non si riscrive. In quel caso conviene segnarlo
    /// esaurito e toglierlo dalla categoria invece di cancellarlo.
    /// - Parameter itemId: Il ``MenuItem`` da rimuovere.
    /// - Throws: Un errore di rete, o un errore di integrità referenziale se
    ///   il piatto è citato da righe d'ordine esistenti.
    public func delete(itemId: UUID) async throws {
        _ = try await client.from("menu_items").delete().eq("id", value: itemId).execute()
    }

    /// Crea o aggiorna una categoria di menù. `id` è sempre presente (lo
    /// genera il chiamante per una categoria nuova): un `upsert` copre
    /// entrambi i casi con un'unica chiamata.
    /// - Parameter category: La categoria da salvare.
    /// - Returns: La categoria come l'ha salvata il server.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    public func saveCategory(_ category: MenuCategory) async throws -> MenuCategory {
        try await client.from("menu_categories").upsert(category)
            .select().single().execute().value
    }

    /// Imposta il coperto di una sala, in centesimi.
    /// - Parameters:
    ///   - roomId: La ``Room`` da aggiornare.
    ///   - cents: Il nuovo coperto, in centesimi.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    public func setCoverCharge(roomId: UUID, cents: Int) async throws {
        struct P: Encodable { let cover_charge_cents: Int }
        _ = try await client.from("rooms").update(P(cover_charge_cents: cents))
            .eq("id", value: roomId).execute()
    }
}
