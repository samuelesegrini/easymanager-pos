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
    let printsBill: Bool
    let opensDrawer: Bool
    let terminalId: String?
    let cashRegisterId: String?
    let lrcMode: String?
    let model: String?
    let connection: String
    let paperColumns: Int?
    let characterSet: String?
    let serialNumber: String?
    let cardPaymentCode: Int?

    var domain: DeviceConfiguration {
        DeviceConfiguration(
            id: id,
            name: name,
            kind: kind,
            driver: driver,
            host: host,
            department: department,
            active: active,
            printsBill: printsBill,
            opensDrawer: opensDrawer,
            terminalId: terminalId,
            cashRegisterId: cashRegisterId,
            lrcMode: lrcMode,
            model: model,
            connection: connection,
            paperColumns: paperColumns,
            characterSet: characterSet,
            serialNumber: serialNumber,
            cardPaymentCode: cardPaymentCode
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
        printsBill = domain.printsBill
        opensDrawer = domain.opensDrawer
        terminalId = domain.terminalId
        cashRegisterId = domain.cashRegisterId
        lrcMode = domain.lrcMode
        model = domain.model
        connection = domain.connection
        paperColumns = domain.paperColumns
        characterSet = domain.characterSet
        serialNumber = domain.serialNumber
        cardPaymentCode = domain.cardPaymentCode
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, driver, host, department, active
        case printsBill, opensDrawer, terminalId, cashRegisterId, lrcMode
        case model, connection, paperColumns, characterSet, serialNumber, cardPaymentCode
    }

    /// Le colonne della `00042` e della `00051`: assenti significa «non configurate».
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(String.self, forKey: .kind)
        driver = try container.decode(String.self, forKey: .driver)
        host = try container.decode(String.self, forKey: .host)
        department = try container.decodeIfPresent(String.self, forKey: .department)
        active = try container.decode(Bool.self, forKey: .active)
        printsBill = try container.decodeIfPresent(Bool.self, forKey: .printsBill) ?? false
        opensDrawer = try container.decodeIfPresent(Bool.self, forKey: .opensDrawer) ?? false
        terminalId = try container.decodeIfPresent(String.self, forKey: .terminalId)
        cashRegisterId = try container.decodeIfPresent(String.self, forKey: .cashRegisterId)
        lrcMode = try container.decodeIfPresent(String.self, forKey: .lrcMode)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        connection = try container.decodeIfPresent(String.self, forKey: .connection) ?? "rete"
        paperColumns = try container.decodeIfPresent(Int.self, forKey: .paperColumns)
        characterSet = try container.decodeIfPresent(String.self, forKey: .characterSet)
        serialNumber = try container.decodeIfPresent(String.self, forKey: .serialNumber)
        cardPaymentCode = try container.decodeIfPresent(Int.self, forKey: .cardPaymentCode)
    }

    /// I campi assenti si scrivono come `null` e non si omettono: con l'upsert
    /// una chiave omessa lascia il valore di prima, e svuotare il numero del
    /// terminale non avrebbe effetto.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encode(driver, forKey: .driver)
        try container.encode(host, forKey: .host)
        try container.encode(department, forKey: .department)
        try container.encode(active, forKey: .active)
        try container.encode(printsBill, forKey: .printsBill)
        try container.encode(opensDrawer, forKey: .opensDrawer)
        try container.encode(terminalId, forKey: .terminalId)
        try container.encode(cashRegisterId, forKey: .cashRegisterId)
        try container.encode(lrcMode, forKey: .lrcMode)
        try container.encode(model, forKey: .model)
        try container.encode(connection, forKey: .connection)
        try container.encode(paperColumns, forKey: .paperColumns)
        try container.encode(characterSet, forKey: .characterSet)
        try container.encode(serialNumber, forKey: .serialNumber)
        try container.encode(cardPaymentCode, forKey: .cardPaymentCode)
    }
}

/// Operazioni sui dispositivi configurati per il locale.
struct SupabaseDevices: DevicesBackend {
    let client: SupabaseClient
    /// Crea il repository sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Tutti i dispositivi, **anche quelli dismessi**, ordinati per nome.
    ///
    /// Chi amministra deve poter rimettere in servizio una stampante messa da
    /// parte; una postazione operativa filtra su `active`.
    /// - Throws: Un errore di rete o di decodifica.
    func devices() async throws(EMCoreError) -> [DeviceConfiguration] {
        try await SupabaseFailureTranslation.read(client: client, operation: "devices.all") {
            let records: [DeviceRecord] = try await client.query("devices")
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
            _ = try await client.query("devices").upsert(DeviceRecord(domain: device)).execute()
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
            _ = try await client.query("devices").delete().eq("id", value: id).execute()
        }
    }
}

extension Devices {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseDevices(client: client))
    }
}
