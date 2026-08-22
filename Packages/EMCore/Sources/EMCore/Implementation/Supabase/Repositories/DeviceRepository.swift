public import Foundation
import Supabase

/// La configurazione di un dispositivo hardware, letta dalla tabella `devices`.
///
/// Sta in ``EMCore`` e non in `EMHardwareKit`: quel package non deve sapere che
/// esiste un database. Da queste righe la composizione dell'app costruisce i
/// driver concreti (per esempio `EpsonPrintDevice`, nel pacchetto `EMEpsonEPOS`)
/// e li registra nell'`HardwareHub` di `EMHardwareKit`.
public struct DeviceRow: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il nome mostrato nel pannello dispositivi.
    public let name: String
    /// Il genere di dispositivo (per esempio `"receipt_printer"`, `"fiscal"`, `"cash_drawer"`).
    public let kind: String
    /// Il driver da istanziare (per esempio `"epson_epos"`).
    public let driver: String
    /// L'indirizzo di rete come `"ip"` oppure `"ip:porta"`.
    public let host: String
    /// Il reparto servito, per le stampanti di comanda; `nil` per i dispositivi senza reparto.
    public let department: String?
    /// `false` per un dispositivo dismesso: resta a database ma non viene caricato.
    public let active: Bool

    /// Crea la configurazione di un dispositivo.
    public init(id: UUID, name: String, kind: String, driver: String,
                host: String, department: String?, active: Bool) {
        self.id = id
        self.name = name
        self.kind = kind
        self.driver = driver
        self.host = host
        self.department = department
        self.active = active
    }
}

/// Operazioni sui dispositivi configurati per il locale.
struct SupabaseDevices: DevicesBackend {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// I dispositivi attivi, ordinati per nome.
    /// - Returns: Le ``DeviceRow`` con ``DeviceRow/active`` a `true`.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func devices() async throws(EMCoreError) -> [DeviceRow] {
        try await SupabaseFailureTranslation.read(client: client, operation: "devices.active") {
            try await client.from("devices").select()
                .eq("active", value: true)
                .order("name").execute().value
        }
    }

    /// Tutti i dispositivi, **anche quelli dismessi**.
    ///
    /// Distinta da ``devices()``: quella carica ciò che l'app deve pilotare,
    /// questa serve a chi amministra e deve poter rimettere in servizio una
    /// stampante messa da parte.
    /// - Throws: Un errore di rete o di decodifica.
    func allDevices() async throws(EMCoreError) -> [DeviceRow] {
        try await SupabaseFailureTranslation.read(client: client, operation: "devices.all") {
            try await client.from("devices").select().order("name").execute().value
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
    func save(_ device: DeviceRow) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "devices.save",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.from("devices").upsert(device).execute()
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

#if DEBUG
public extension DeviceRow {
    static let previewList = [
        DeviceRow(id: UUID(), name: "Stampante Cucina", kind: "receipt_printer",
                  driver: "epson_epos", host: "192.168.1.50", department: "cucina", active: true),
        DeviceRow(id: UUID(), name: "Stampante Bar", kind: "receipt_printer",
                  driver: "epson_epos", host: "192.168.1.51", department: "bar", active: true),
        DeviceRow(id: UUID(), name: "Cassetto contanti", kind: "cash_drawer",
                  driver: "epson_epos", host: "192.168.1.50", department: nil, active: true),
    ]
}
#endif
