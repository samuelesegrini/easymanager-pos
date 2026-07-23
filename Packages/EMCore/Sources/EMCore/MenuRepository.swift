import Foundation
import Supabase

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
}
