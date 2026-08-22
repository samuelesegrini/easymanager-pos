public import Foundation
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

}

/// Operazioni sul menù: categorie, piatti e disponibilità.
struct SupabaseMenuCatalog: MenuCatalogBackend {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Le categorie del menù, ordinate per visualizzazione.
    /// - Returns: Le ``MenuCategory`` ordinate per ``MenuCategory/sort``.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func orderingCatalog() async throws(EMCoreError) -> OrderingCatalog {
        async let categoriesResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [MenuCategory] in
            try await categories()
        }
        async let itemsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [MenuItem] in
            try await items()
        }
        async let priceListsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [PriceList] in
            try await priceLists()
        }
        async let groupsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [ComboGroup] in
            try await comboGroups()
        }
        async let optionsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [ComboOption] in
            try await comboOptions()
        }
        async let devicesResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [DeviceRow] in
            try await SupabaseDevices(client: client).devices()
        }

        return try await OrderingCatalog(
            categories: categoriesResult.get(),
            items: itemsResult.get(),
            priceLists: priceListsResult.get(),
            comboGroups: groupsResult.get(),
            comboOptions: optionsResult.get(),
            devices: devicesResult.get()
        )
    }

    func categories() async throws(EMCoreError) -> [MenuCategory] {
        try await SupabaseFailureTranslation.read(client: client, operation: "menu.categories") {
            let state = signposter.beginInterval(
                "load menu categories",
                id: signposter.makeSignpostID()
            )
            defer { signposter.endInterval("load menu categories", state) }
            return try await client.from("menu_categories").select()
                .order("sort").execute().value
        }
    }

    /// I piatti del menù, ordinati per visualizzazione.
    /// - Returns: I ``MenuItem`` ordinati per ``MenuItem/sort``.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func items() async throws(EMCoreError) -> [MenuItem] {
        try await SupabaseFailureTranslation.read(client: client, operation: "menu.items") {
            let state = signposter.beginInterval(
                "load menu items",
                id: signposter.makeSignpostID()
            )
            defer { signposter.endInterval("load menu items", state) }
            return try await client.from("menu_items").select()
                .order("sort").execute().value
        }
    }

    /// Segna un piatto come esaurito o di nuovo disponibile.
    /// - Parameters:
    ///   - itemId: Il ``MenuItem`` da aggiornare.
    ///   - flag: `true` per esaurito, `false` per disponibile.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    func setSoldOut(itemId: UUID, _ flag: Bool) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.setSoldOut",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("set_sold_out", params: RPCParams.postgres([
                "item_id": itemId,
                "flag": flag,
            ])).execute()
        }
    }

    /// Crea o aggiorna un piatto. Scrive direttamente su `menu_items`: la
    /// policy `admin_write_items` c'è già dal `00001`, serviva solo chi la usasse.
    /// - Parameter draft: La bozza da salvare; `draft.id` nullo crea un piatto nuovo.
    /// - Returns: Il piatto come l'ha salvato il server.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    func save(_ draft: MenuItemDraft) async throws(EMCoreError) -> MenuItem {
        try await SupabaseFailureTranslation.call(
            operation: "menu.saveItem",
            disposition: .mayHaveCommitted
        ) {
            if let id = draft.id {
                return try await client.from("menu_items").update(draft)
                    .eq("id", value: id).select().single().execute().value
            }
            return try await client.from("menu_items").insert(draft)
                .select().single().execute().value
        }
    }

    /// Cancella un piatto. Fallisce se ci sono righe d'ordine che lo citano —
    /// giusto così: lo storico non si riscrive. In quel caso conviene segnarlo
    /// esaurito e toglierlo dalla categoria invece di cancellarlo.
    /// - Parameter itemId: Il ``MenuItem`` da rimuovere.
    /// - Throws: Un errore di rete, o un errore di integrità referenziale se
    ///   il piatto è citato da righe d'ordine esistenti.
    func delete(itemId: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.deleteItem",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("menu_items").delete().eq("id", value: itemId).execute()
        }
    }

    /// Crea o aggiorna una categoria di menù. `id` è sempre presente (lo
    /// genera il chiamante per una categoria nuova): un `upsert` copre
    /// entrambi i casi con un'unica chiamata.
    /// - Parameter category: La categoria da salvare.
    /// - Returns: La categoria come l'ha salvata il server.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    func saveCategory(_ category: MenuCategory) async throws(EMCoreError) -> MenuCategory {
        try await SupabaseFailureTranslation.call(
            operation: "menu.saveCategory",
            disposition: .mayHaveCommitted
        ) {
            try await client.from("menu_categories").upsert(category)
                .select().single().execute().value
        }
    }

    /// Cancella una categoria di menù.
    ///
    /// Fallisce se ci sono piatti che la citano — `menu_items.category_id` è
    /// `not null` e senza cascata — ed è giusto così: una categoria che sparisce
    /// sotto i piatti li lascerebbe orfani. Prima vanno spostati.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o un
    ///   errore di integrità referenziale se la categoria ha ancora piatti.
    func deleteCategory(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.deleteCategory",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("menu_categories").delete().eq("id", value: id).execute()
        }
    }

    /// Imposta il coperto di una sala, in centesimi.
    /// - Parameters:
    ///   - roomId: La ``Room`` da aggiornare.
    ///   - cents: Il nuovo coperto, in centesimi.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    func setCoverCharge(roomId: UUID, cents: Int) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.setCoverCharge",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("rooms")
                .update(RPCParams(["cover_charge_cents": cents]))
                .eq("id", value: roomId).execute()
        }
    }

    /// I listini configurati, in ordine di nome.
    /// - Returns: I ``PriceList`` del locale.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func priceLists() async throws(EMCoreError) -> [PriceList] {
        try await SupabaseFailureTranslation.read(client: client, operation: "menu.priceLists") {
            try await client.from("price_lists").select().order("name").execute().value
        }
    }

    /// Dichiara (o revoca) una sala come banco.
    ///
    /// I tavoli di una sala di banco diventano gli slot dove la cassa parcheggia
    /// gli scontrini, e la mappa di sala smette di disegnarli.
    /// - Parameters:
    ///   - roomId: La ``Room`` da aggiornare.
    ///   - isCounter: `true` per farne un banco.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin.
    func setCounterRoom(roomId: UUID, isCounter: Bool) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.setCounterRoom",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("rooms")
                .update(RPCParams(["is_counter": isCounter]))
                .eq("id", value: roomId).execute()
        }
    }

    /// I gruppi di scelta di tutti i menù composti.
    ///
    /// Sono una manciata di righe: si leggono in blocco e si filtrano per piatto
    /// a schermo, invece di una query a ogni tap sul menù.
    func comboGroups() async throws(EMCoreError) -> [ComboGroup] {
        try await SupabaseFailureTranslation.read(client: client, operation: "menu.comboGroups") {
            try await client.from("combo_groups").select().order("sort").execute().value
        }
    }

    /// Le opzioni di tutti i gruppi.
    func comboOptions() async throws(EMCoreError) -> [ComboOption] {
        try await SupabaseFailureTranslation.read(client: client, operation: "menu.comboOptions") {
            try await client.from("combo_options").select().execute().value
        }
    }

    /// Crea o aggiorna un gruppo di scelta. `id` lo genera il chiamante: un
    /// `upsert` copre creazione e modifica, come per le categorie di menù.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    @discardableResult
    func saveComboGroup(_ group: ComboGroup) async throws(EMCoreError) -> ComboGroup {
        try await SupabaseFailureTranslation.call(
            operation: "menu.saveComboGroup",
            disposition: .mayHaveCommitted
        ) {
            try await client.from("combo_groups").upsert(group)
                .select().single().execute().value
        }
    }

    /// Elimina un gruppo e le sue opzioni (cascata sul database).
    func deleteComboGroup(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.deleteComboGroup",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("combo_groups").delete().eq("id", value: id).execute()
        }
    }

    /// Crea o aggiorna un'opzione dentro un gruppo.
    @discardableResult
    func saveComboOption(_ option: ComboOption) async throws(EMCoreError) -> ComboOption {
        try await SupabaseFailureTranslation.call(
            operation: "menu.saveComboOption",
            disposition: .mayHaveCommitted
        ) {
            try await client.from("combo_options").upsert(option)
                .select().single().execute().value
        }
    }

    /// Toglie un'opzione da un gruppo.
    func deleteComboOption(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.deleteComboOption",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("combo_options").delete().eq("id", value: id).execute()
        }
    }

    /// Quale listino varrebbe adesso su un canale, secondo la regola del server.
    ///
    /// La regola (canale, fascia oraria, giorno, default) vive **solo** nel
    /// database: qui si chiede a lui invece di riscriverla in Swift, perché due
    /// copie di una regola sui prezzi prima o poi divergono. Serve alla sala per
    /// mostrare i prezzi giusti su un tavolo non ancora aperto, dove il listino
    /// non è ancora congelato su nessun ordine.
    /// - Parameter channel: Il canale (`sala`, `asporto`, `delivery`).
    /// - Returns: Il listino che si applicherebbe ora, o `nil` per i prezzi di menù.
    /// - Throws: Un errore di rete o dell'RPC.
    func resolvePriceList(channel: OrderChannel) async throws(EMCoreError) -> UUID? {
        try await SupabaseFailureTranslation.read(client: client, operation: "menu.resolvePriceList") {
            try await client.rpc("resolve_price_list",
                                 params: RPCParams.postgres([
                                     "channel": channel,
                                 ]))
                .execute().value
        }
    }

    /// I prezzi di un listino.
    /// - Parameter listId: Il ``PriceList`` di cui leggere gli override.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func priceListItems(listId: UUID) async throws(EMCoreError) -> [PriceListItem] {
        try await SupabaseFailureTranslation.read(client: client, operation: "menu.priceListItems") {
            try await client.from("price_list_items").select()
                .eq("price_list_id", value: listId).execute().value
        }
    }

    /// I prezzi di un listino in forma pronta per ``applyPriceList(_:to:)``.
    ///
    /// Nessun vincolo impedisce due righe per lo stesso piatto: se capita vince
    /// l'ultima, invece di terminare il processo come faceva
    /// `Dictionary(uniqueKeysWithValues:)`.
    /// - Parameter listId: Il listino da leggere.
    /// - Returns: I prezzi in centesimi, per identificativo di piatto.
    func priceOverrides(listId: UUID) async throws(EMCoreError) -> [UUID: Int] {
        Dictionary(try await priceListItems(listId: listId).map { ($0.menuItemId, $0.priceCents) },
                   uniquingKeysWith: { _, ultimo in ultimo })
    }

    /// Crea o aggiorna un listino. `id` lo genera il chiamante, come per le
    /// categorie di menù: un `upsert` copre entrambi i casi.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    @discardableResult
    func savePriceList(_ list: PriceList) async throws(EMCoreError) -> PriceList {
        try await SupabaseFailureTranslation.call(
            operation: "menu.savePriceList",
            disposition: .mayHaveCommitted
        ) {
            try await client.from("price_lists").upsert(list)
                .select().single().execute().value
        }
    }

    /// Elimina un listino e i suoi prezzi (cascata sul database).
    ///
    /// Il database rifiuta se ci sono ordini che lo citano: lo storico non si
    /// riscrive, e un ordine che punta a un listino sparito non saprebbe più
    /// dire con quali prezzi è nato.
    /// - Throws: Un errore di rete, o un errore di integrità referenziale.
    func deletePriceList(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.deletePriceList",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("price_lists").delete().eq("id", value: id).execute()
        }
    }

    /// Imposta il prezzo di un piatto dentro un listino.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    func setListPrice(listId: UUID, itemId: UUID, cents: Int) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.setListPrice",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("price_list_items")
                .upsert(PriceListItem(
                    priceListId: listId,
                    menuItemId: itemId,
                    priceCents: cents
                ))
                .execute()
        }
    }

    /// Toglie l'override: il piatto torna al prezzo di menù su quel listino.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    func removeListPrice(listId: UUID, itemId: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "menu.removeListPrice",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("price_list_items").delete()
                .eq("price_list_id", value: listId)
                .eq("menu_item_id", value: itemId).execute()
        }
    }
}

extension MenuCatalog {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseMenuCatalog(client: client))
    }
}
