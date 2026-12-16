import Foundation
import EMCore
import EMCoreDomain

// MARK: - Hardware

/// La superficie dei dispositivi posseduta dall'app.
protocol HardwareAdminData: Sendable {
    /// I dispositivi attivi: quelli che la postazione userebbe adesso.
    func active() async throws(AdminDataFailure) -> [DeviceConfiguration]
    /// Tutti, disattivati compresi: è la schermata di amministrazione.
    func all() async throws(AdminDataFailure) -> [DeviceConfiguration]
    func save(_ device: DeviceConfiguration) async throws(AdminDataFailure)
}

struct EMCoreHardwareAdminData: HardwareAdminData {
    let devices: Devices

    func active() async throws(AdminDataFailure) -> [DeviceConfiguration] {
        try await all().filter(\.active)
    }

    func all() async throws(AdminDataFailure) -> [DeviceConfiguration] {
        try await admin { try await devices.devices() }
    }

    func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) {
        try await admin { try await devices.save(device) }
    }
}

// MARK: - Personale

/// Una scheda di personale come la si salva: anagrafica e PIN insieme.
///
/// Sono un gesto solo. Separati, una caduta di rete fra i due passi lascia la
/// persona aggiornata e il PIN quello di prima — e nessuno se ne accorge finché
/// qualcuno non prova a sbloccare il turno.
struct StaffEdit: Sendable, Equatable {
    var id: UUID?
    var name: String
    var permissions: [String]
    var active: Bool
    /// Vuoto significa «lascia il PIN che c'è». Per una persona nuova è
    /// obbligatorio, perché senza non potrebbe sbloccare niente.
    var pin: String
}

/// La superficie del personale posseduta dall'app.
protocol WorkforceAdminData: Sendable {
    func all() async throws(AdminDataFailure) -> [Staff]
    func active() async throws(AdminDataFailure) -> [Staff]
    func save(_ edit: StaffEdit) async throws(AdminDataFailure)
}

struct EMCoreWorkforceAdminData: WorkforceAdminData {
    let workforce: Workforce

    func all() async throws(AdminDataFailure) -> [Staff] {
        try await admin { try await workforce.allStaff() }
    }

    func active() async throws(AdminDataFailure) -> [Staff] {
        try await all().filter(\.active)
    }

    func save(_ edit: StaffEdit) async throws(AdminDataFailure) {
        try await admin {
            guard let id = edit.id else {
                _ = try await workforce.createStaff(
                    name: edit.name, pin: edit.pin, permissions: edit.permissions
                )
                return
            }
            try await workforce.updateStaff(
                id: id, name: edit.name, permissions: edit.permissions, active: edit.active
            )
            guard !edit.pin.isEmpty else { return }
            try await workforce.setPin(staffId: id, pin: edit.pin)
        }
    }
}

// MARK: - Integrazioni

/// La superficie del diario delle integrazioni posseduta dall'app.
protocol IntegrationLogData: Sendable {
    func recent(limit: Int) async throws(AdminDataFailure) -> [IntegrationEvent]
    /// I codici dei portali che hanno fatto fallire un ordine e non sono mappati.
    func itemsToMap() async throws(AdminDataFailure) -> [ExternalItemToMap]
    func map(_ item: ExternalItemToMap, to menuItemID: UUID) async throws(AdminDataFailure)
    /// Riprova un evento fallito; l'esito torna come valore.
    func retry(eventID: UUID) async throws(AdminDataFailure) -> RetryOutcome
}

struct EMCoreIntegrationLogData: IntegrationLogData {
    let integrations: Integrations

    func recent(limit: Int) async throws(AdminDataFailure) -> [IntegrationEvent] {
        try await admin { try await integrations.recentEvents(limit: limit) }
    }

    func itemsToMap() async throws(AdminDataFailure) -> [ExternalItemToMap] {
        try await admin { try await integrations.itemsToMap() }
    }

    func map(_ item: ExternalItemToMap, to menuItemID: UUID) async throws(AdminDataFailure) {
        try await admin {
            try await integrations.mapItem(source: item.source, externalRef: item.externalRef,
                                           menuItemId: menuItemID)
        }
    }

    func retry(eventID: UUID) async throws(AdminDataFailure) -> RetryOutcome {
        try await admin { try await integrations.retry(eventId: eventID) }
    }
}

/// La capienza delle prenotazioni: il massimo di coperti prenotabili nello
/// stesso momento. Legge chiunque prenoti, scrive solo l'admin (`00037`).
protocol ReservationCapacityData: Sendable {
    /// `nil` = nessun limite.
    func capacity() async throws(AdminDataFailure) -> Int?
    func setCapacity(_ maxCovers: Int?) async throws(AdminDataFailure)
}

struct EMCoreReservationCapacityData: ReservationCapacityData {
    let reservations: Reservations

    func capacity() async throws(AdminDataFailure) -> Int? {
        try await admin { try await reservations.capacity() }
    }

    func setCapacity(_ maxCovers: Int?) async throws(AdminDataFailure) {
        try await admin { try await reservations.setCapacity(maxCovers) }
    }
}
