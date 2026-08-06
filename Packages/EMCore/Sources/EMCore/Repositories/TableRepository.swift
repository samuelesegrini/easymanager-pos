import Foundation
import Supabase

/// L'accesso alla piantina della sala su Supabase: sale e stato dei tavoli.
public struct TableRepository: Sendable {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    public init(client: SupabaseClient) {
        self.client = client
    }

    /// Le sale del locale, ordinate per visualizzazione.
    /// - Returns: Le ``Room`` ordinate per ``Room/sort``.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func rooms() async throws -> [Room] {
        try await client.from("rooms").select().order("sort").execute().value
    }

    /// Lo stato corrente di tutti i tavoli, per sala e per nome.
    /// - Returns: I ``TableStatus`` di ogni tavolo.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func tableStatus() async throws -> [TableStatus] {
        try await client.from("table_status").select()
            .order("room_id").order("name").execute().value
    }
}
