internal import EMCoreDomain
import Foundation
import Supabase

struct DeviceRecord: Codable, Sendable {
    let id: UUID
    let name: String
    let kind: String
    let driver: String
    let host: String
    let department: String?
    let active: Bool

    var domain: DeviceConfiguration {
        DeviceConfiguration(
            id: id,
            name: name,
            kind: kind,
            driver: driver,
            host: host,
            department: department,
            active: active
        )
    }

    init(domain: DeviceConfiguration) {
        id = domain.id
        name = domain.name
        kind = domain.kind
        driver = domain.driver
        host = domain.host
        department = domain.department
        active = domain.active
    }
}

/// Operazioni sui dispositivi configurati per il locale.
struct SupabaseDevices: DevicesBackend {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// I dispositivi attivi, ordinati per nome.
    /// - Returns: Le configurazioni con `active` a `true`.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func devices() async throws(EMCoreError) -> [DeviceConfiguration] {
        try await SupabaseFailureTranslation.read(client: client, operation: "devices.active") {
            let records: [DeviceRecord] = try await client.from("devices").select()
                .eq("active", value: true)
                .order("name").execute().value
            return records.map(\.domain)
        }
    }

    /// Tutti i dispositivi, **anche quelli dismessi**.
    ///
    /// Distinta da ``devices()``: quella carica ciò che l'app deve pilotare,
    /// questa serve a chi amministra e deve poter rimettere in servizio una
    /// stampante messa da parte.
    /// - Throws: Un errore di rete o di decodifica.
    func allDevices() async throws(EMCoreError) -> [DeviceConfiguration] {
        try await SupabaseFailureTranslation.read(client: client, operation: "devices.all") {
            let records: [DeviceRecord] = try await client.from("devices")
                .select().order("name").execute().value
            return records.map(\.domain)
        }
    }

    /// Crea o aggiorna un dispositivo.
    ///
    /// `upsert` sull'identificativo, come le categorie di menù: l'id lo genera
    /// il chiamante, e un solo giro copre creazione e modifica.
    /// - Throws: Un errore di rete, `42501` da una postazione non admin, o la
    ///   violazione dell'indice unico se si accende un **secondo** registratore
    ///   fiscale — due RT insieme spaccherebbero i corrispettivi su due
    ///   dispositivi.
    func save(_ device: DeviceConfiguration) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "devices.save",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("devices").upsert(DeviceRecord(domain: device)).execute()
        }
    }

    /// Cancella un dispositivo mai usato.
    ///
    /// Per uno già in servizio conviene `active = false`: resta a database e la
    /// diagnostica passata continua ad avere senso.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin.
    func delete(id: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "devices.delete",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("devices").delete().eq("id", value: id).execute()
        }
    }
}

extension Devices {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseDevices(client: client))
    }
}
