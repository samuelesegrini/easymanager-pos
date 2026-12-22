internal import EMCoreDomain
import Foundation
import Supabase

/// L'accesso al magazzino: giacenze, ricerca per barcode, movimenti, scadenze, lista spesa.
///
/// Le scritture su `stock_movements` passano da `record_movement` (solo admin); lo
/// scarico automatico per ricetta lo fa un trigger sul database quando si invia una
/// comanda, quindi qui non c'è un metodo per quello: succede da sé, su ogni canale.
struct SupabaseInventory: InventoryBackend {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Le giacenze di tutti i prodotti, per nome.
    /// - Returns: I ``ProductStock`` con la giacenza calcolata dai movimenti.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func overview() async throws(EMCoreError) -> InventoryOverview {
        async let stockResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [ProductStock] in
            try await stock()
        }
        async let expiringResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [ExpiringLot] in
            try await expiring()
        }
        async let shoppingResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [ShoppingItem] in
            try await shoppingList()
        }
        async let costsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [ProductCost] in
            try await costs()
        }

        return try await InventoryOverview(
            stock: stockResult.get(),
            expiring: expiringResult.get(),
            shopping: shoppingResult.get(),
            costs: costsResult.get()
        )
    }

    func stock() async throws(EMCoreError) -> [ProductStock] {
        try await SupabaseFailureTranslation.read(client: client, operation: "inventory.stock") {
            try await client.query("product_stock").select().order("name").execute().value
        }
    }

    /// Il prodotto con questo codice a barre, se censito.
    /// - Parameter barcode: Il codice letto dallo scanner.
    /// - Returns: Il ``ProductStock`` corrispondente, o `nil` se il barcode è sconosciuto.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func productBy(barcode: String) async throws(EMCoreError) -> ProductStock? {
        try await SupabaseFailureTranslation.read(client: client, operation: "inventory.productByBarcode") {
            let rows: [ProductStock] = try await client.query("product_stock").select()
                .eq("barcode", value: barcode).limit(1).execute().value
            return rows.first
        }
    }

    /// Crea un prodotto in anagrafica (serve il ruolo admin).
    /// - Returns: L'identificativo del prodotto creato.
    /// - Throws: Un errore di rete o di permesso se l'inserimento fallisce.
    @discardableResult
    func createProduct(barcode: String?, name: String, unit: String,
                              minStock: Double) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "inventory.createProduct",
            disposition: .mayHaveCommitted
        ) {
            struct Created: Decodable { let id: UUID }
            let created: Created = try await client.query("products")
                .insert(RPCParams([
                    "barcode": barcode,
                    "name": name,
                    "unit": unit,
                    "min_stock": minStock,
                ]))
                .select("id").single().execute().value
            return created.id
        }
    }

    /// Registra un movimento manuale (carico, scarico per spreco, rettifica).
    /// - Returns: L'identificativo del movimento creato.
    /// - Throws: Un errore di rete o dell'RPC (ruolo non autorizzato, quantità nulla).
    @discardableResult
    func recordMovement(productId: UUID, quantity: Double, lot: String?,
                               expiry: Date?, kind: MovementKind,
                               staffId: UUID?,
                               unitCostCents: Int? = nil) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "inventory.recordMovement",
            disposition: .mayHaveCommitted
        ) {
            let encodedExpiry = expiry.map(PostgresDay<UTCDay>.stringa)
            return try await client.rpc(
                "record_movement",
                params: RPCParams.postgres([
                    "product_id": productId,
                    "quantity": quantity,
                    "lot": lot,
                    "expiry": encodedExpiry,
                    "kind": kind,
                    "staff_id": staffId,
                    "unit_cost_cents": unitCostCents,
                ])
            ).execute().value
        }
    }

    /// Il costo e il valore di ogni prodotto in giacenza.
    /// - Throws: Un errore di rete o di decodifica.
    func costs() async throws(EMCoreError) -> [ProductCost] {
        try await SupabaseFailureTranslation.read(client: client, operation: "inventory.costs") {
            try await client.query("product_cost").select().order("name").execute().value
        }
    }

    /// Il costo dei piatti che hanno una ricetta.
    /// - Throws: Un errore di rete o di decodifica.
    func dishCosts() async throws(EMCoreError) -> [DishCost] {
        try await SupabaseFailureTranslation.read(client: client, operation: "inventory.dishCosts") {
            try await client.query("dish_cost").select().order("name").execute().value
        }
    }

    /// Le righe di ricetta di un piatto.
    /// - Parameter menuItemId: Il piatto di cui leggere la ricetta.
    /// - Throws: Un errore di rete o di decodifica.
    /// La scheda ricetta in una lettura sola, come la chiede il dominio.
    ///
    /// Le quattro query restano quattro — il database non ha una vista che le
    /// unisca — ma partono insieme e arrivano insieme, invece di essere
    /// sequenziate da chi disegna la schermata.
    func recipeSheet(menuItemId: UUID) async throws(EMCoreError) -> RecipeSheet {
        async let itemsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [RecipeItem] in
            try await recipe(menuItemId: menuItemId)
        }
        async let overviewResult = captureEMCoreResult {
            () async throws(EMCoreError) -> InventoryOverview in
            try await overview()
        }
        async let costsResult = captureEMCoreResult {
            () async throws(EMCoreError) -> [DishCost] in
            try await dishCosts()
        }
        let items = try await itemsResult.get()
        let panoramica = try await overviewResult.get()
        let costi = try await costsResult.get()
        return RecipeSheet(
            items: items,
            products: panoramica.stock,
            costs: panoramica.costs,
            dishCost: costi.first { $0.menuItemId == menuItemId }
        )
    }

    func recipe(menuItemId: UUID) async throws(EMCoreError) -> [RecipeItem] {
        try await SupabaseFailureTranslation.read(client: client, operation: "inventory.recipe") {
            try await client.query("recipe_items").select()
                .eq("menu_item_id", value: menuItemId).execute().value
        }
    }

    /// Aggiunge o aggiorna un ingrediente della ricetta.
    ///
    /// `upsert` sul vincolo `(menu_item_id, product_id)`: ripetere lo stesso
    /// ingrediente ne cambia la quantità invece di crearne un doppione.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin.
    func saveRecipeItem(menuItemId: UUID, productId: UUID,
                               quantity: Double) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "inventory.saveRecipeItem",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("recipe_items")
                .upsert(RPCParams([
                    "menu_item_id": menuItemId,
                    "product_id": productId,
                    "quantity": quantity,
                ]), onConflict: "menu_item_id,product_id")
                .execute()
        }
    }

    /// Toglie un ingrediente dalla ricetta.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin.
    func deleteRecipeItem(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "inventory.deleteRecipeItem",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("recipe_items").delete().eq("id", value: id).execute()
        }
    }

    /// I lotti con scadenza, i più prossimi prima.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func expiring() async throws(EMCoreError) -> [ExpiringLot] {
        try await SupabaseFailureTranslation.read(client: client, operation: "inventory.expiring") {
            try await client.query("expiring_lots").select().execute().value
        }
    }

    /// La lista della spesa: i prodotti sotto la loro soglia minima.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func shoppingList() async throws(EMCoreError) -> [ShoppingItem] {
        try await SupabaseFailureTranslation.read(client: client, operation: "inventory.shoppingList") {
            try await client.query("shopping_list").select().order("name").execute().value
        }
    }
}

extension Inventory {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseInventory(client: client))
    }
}
