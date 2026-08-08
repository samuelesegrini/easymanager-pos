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

    // MARK: - La sala si disegna
    //
    // Fino al Piano 14 questo repository era in sola lettura, e la mappa
    // arrivava dalle 86 righe di `seed.sql`: il locale non poteva aggiungere il
    // dehors a maggio, spostare un tavolo o cambiare i posti di una sala. Il
    // Piano 3 prometteva un «editor mappa» e ne era arrivata solo la metà che
    // legge.

    /// Crea o rinomina una sala.
    ///
    /// L'id lo genera il chiamante, come per le categorie di menù: un `upsert`
    /// copre creazione e modifica.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin — il
    ///   trigger `rooms_only_cover_without_admin` lascia passare solo il
    ///   coperto a chi admin non è.
    public func saveRoom(id: UUID, name: String, sort: Int) async throws {
        _ = try await client.from("rooms")
            .upsert(RPCParams(["id": id, "name": name, "sort": sort]))
            .execute()
    }

    /// Cancella una sala **e i suoi tavoli** (`on delete cascade`).
    ///
    /// Fallisce se un tavolo della sala ha ordini: `orders.table_id` non
    /// cascata, e lo storico non si riscrive.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o un
    ///   errore di integrità referenziale se la sala ha conti nello storico.
    public func deleteRoom(id: UUID) async throws {
        _ = try await client.from("rooms").delete().eq("id", value: id).execute()
    }

    /// Crea o aggiorna un tavolo: nome, posti, forma e posizione sulla mappa.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o la
    ///   violazione di `unique (room_id, name)` se in quella sala il nome è già
    ///   preso.
    public func saveTable(id: UUID, roomId: UUID, name: String, seats: Int,
                          posX: Double, posY: Double, shape: String) async throws {
        _ = try await client.from("tables")
            .upsert(RPCParams([
                "id": id, "room_id": roomId, "name": name, "seats": seats,
                "pos_x": posX, "pos_y": posY, "shape": shape,
            ]))
            .execute()
    }

    /// Cancella un tavolo mai usato.
    ///
    /// Per uno con storico conviene spostarlo fuori dalla mappa o rinominarlo:
    /// `orders.table_id` lo cita, e i conti passati devono continuare a dire su
    /// che tavolo sono stati.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o un
    ///   errore di integrità referenziale se il tavolo ha conti.
    public func deleteTable(id: UUID) async throws {
        _ = try await client.from("tables").delete().eq("id", value: id).execute()
    }
}
