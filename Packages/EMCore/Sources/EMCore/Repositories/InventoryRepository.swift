import Foundation
import Supabase

/// L'accesso al magazzino: giacenze, ricerca per barcode, movimenti, scadenze, lista spesa.
///
/// Le scritture su `stock_movements` passano da `record_movement` (solo admin); lo
/// scarico automatico per ricetta lo fa un trigger sul database quando si invia una
/// comanda, quindi qui non c'è un metodo per quello: succede da sé, su ogni canale.
public struct InventoryRepository: Sendable {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) { self.client = client }

    /// Le giacenze di tutti i prodotti, per nome.
    /// - Returns: I ``ProductStock`` con la giacenza calcolata dai movimenti.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func stock() async throws -> [ProductStock] {
        try await client.from("product_stock").select().order("name").execute().value
    }

    /// Il prodotto con questo codice a barre, se censito.
    /// - Parameter barcode: Il codice letto dallo scanner.
    /// - Returns: Il ``ProductStock`` corrispondente, o `nil` se il barcode è sconosciuto.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func productBy(barcode: String) async throws -> ProductStock? {
        let rows: [ProductStock] = try await client.from("product_stock").select()
            .eq("barcode", value: barcode).limit(1).execute().value
        return rows.first
    }

    /// Crea un prodotto in anagrafica (serve il ruolo admin).
    /// - Returns: L'identificativo del prodotto creato.
    /// - Throws: Un errore di rete o di permesso se l'inserimento fallisce.
    @discardableResult
    public func createProduct(barcode: String?, name: String, unit: String,
                              minStock: Double) async throws -> UUID {
        struct Created: Decodable { let id: UUID }
        let created: Created = try await client.from("products")
            .insert(RPCParams([
                "barcode": barcode,   // null esplicito, non chiave omessa
                "name": name,
                "unit": unit,
                "min_stock": minStock,
            ]))
            .select("id").single().execute().value
        return created.id
    }

    /// Registra un movimento manuale (carico, scarico per spreco, rettifica).
    /// - Returns: L'identificativo del movimento creato.
    /// - Throws: Un errore di rete o dell'RPC (ruolo non autorizzato, quantità nulla).
    @discardableResult
    public func recordMovement(productId: UUID, quantity: Double, lot: String?,
                               expiry: Date?, kind: MovementKind,
                               staffId: UUID?) async throws -> UUID {
        try await client.rpc("record_movement", params: RPCParams([
            "p_product_id": productId,
            "p_quantity": quantity,
            "p_lot": lot,
            "p_expiry": expiry.map(PostgresDay<UTCDay>.stringa),
            "p_kind": kind.rawValue,
            "p_staff_id": staffId,
        ])).execute().value
    }

    /// I lotti con scadenza, i più prossimi prima.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func expiring() async throws -> [ExpiringLot] {
        try await client.from("expiring_lots").select().execute().value
    }

    /// La lista della spesa: i prodotti sotto la loro soglia minima.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func shoppingList() async throws -> [ShoppingItem] {
        try await client.from("shopping_list").select().order("name").execute().value
    }
}
