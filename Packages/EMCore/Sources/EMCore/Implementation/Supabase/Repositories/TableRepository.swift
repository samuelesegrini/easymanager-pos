internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// Operazioni sulla piantina: sale e stato dei tavoli.
struct SupabaseTables: TablesBackend {
    let client: SupabaseClient

    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) {
        self.client = client
    }

    /// Le sale del locale, ordinate per visualizzazione.
    /// - Returns: Le ``Room`` ordinate per ``Room/sort``.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func rooms() async throws(EMCoreError) -> [Room] {
        try await SupabaseFailureTranslation.read(client: client, operation: "tables.rooms") {
            try await client.query("rooms").select().order("sort").execute().value
        }
    }

    /// Lo stato corrente di tutti i tavoli, per sala e per nome.
    /// - Returns: I ``TableStatus`` di ogni tavolo.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func tableStatus() async throws(EMCoreError) -> [TableStatus] {
        try await SupabaseFailureTranslation.read(client: client, operation: "tables.tableStatus") {
            try await client.query("table_status").select()
                .order("room_id").order("name").execute().value
        }
    }

    /// Authoritative floor snapshots followed by newest-value-buffered updates.
    func floorUpdates() -> AsyncStream<ResourceUpdate<TableSnapshot, EMCoreError>> {
        SupabaseSnapshotObservation.updates(
            client: client,
            tables: ["rooms", "tables", "orders", "order_lines", "reservations"]
        ) {
            () async throws(EMCoreError) -> TableSnapshot in
            async let rooms = SupabaseFailureTranslation.result {
                () async throws(EMCoreError) -> [Room] in
                try await self.rooms()
            }
            async let tables = SupabaseFailureTranslation.result {
                () async throws(EMCoreError) -> [TableStatus] in
                try await self.tableStatus()
            }
            let (roomResult, tableResult) = await (rooms, tables)
            return try TableSnapshot(rooms: roomResult.get(), tables: tableResult.get())
        }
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
    func saveRoom(id: UUID, name: String, sort: Int) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "tables.saveRoom",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("rooms")
                .upsert(RPCParams(["id": id, "name": name, "sort": sort]))
                .execute()
        }
    }

    /// Cancella una sala **e i suoi tavoli** (`on delete cascade`).
    ///
    /// Fallisce se un tavolo della sala ha ordini: `orders.table_id` non
    /// cascata, e lo storico non si riscrive.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o un
    ///   errore di integrità referenziale se la sala ha conti nello storico.
    func deleteRoom(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "tables.deleteRoom",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("rooms").delete().eq("id", value: id).execute()
        }
    }

    /// Crea o aggiorna un tavolo: nome, posti, forma e posizione sulla mappa.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o la
    ///   violazione di `unique (room_id, name)` se in quella sala il nome è già
    ///   preso.
    func saveTable(id: UUID, roomId: UUID, name: String, seats: Int,
                          posX: Double, posY: Double, shape: String) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "tables.saveTable",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("tables")
                .upsert(RPCParams([
                    "id": id, "room_id": roomId, "name": name, "seats": seats,
                    "pos_x": posX, "pos_y": posY, "shape": shape,
                ]))
                .execute()
        }
    }

    /// Cancella un tavolo mai usato.
    ///
    /// Per uno con storico conviene spostarlo fuori dalla mappa o rinominarlo:
    /// `orders.table_id` lo cita, e i conti passati devono continuare a dire su
    /// che tavolo sono stati.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o un
    ///   errore di integrità referenziale se il tavolo ha conti.
    func deleteTable(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "tables.deleteTable",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("tables").delete().eq("id", value: id).execute()
        }
    }

    func markClean(tableId: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "tables.markClean",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("mark_table_clean", params: RPCParams.postgres([
                "table_id": tableId,
            ])).execute()
        }
    }
}

extension Tables {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseTables(client: client))
    }
}
