import Foundation
import Observation
import EMCoreDomain
import EMFiscalIT
import EMHardwareKit

/// L'interrogazione della RT sull'esito di trasmissione, come stato che si può
/// guidare.
///
/// È la schermata che si apre quando il commercialista chiede perché una
/// giornata non risulta trasmessa: interroga il dispositivo vero e mostra il
/// grezzo. Guidarla senza una RT in rete è l'unico modo di provare cosa succede
/// quando il registratore non c'è, non risponde, o risponde qualcosa che non si
/// sa leggere.
@Observable
@MainActor
final class DiagnosticaFiscaleModel {
    private(set) var dispositivi: [DeviceConfiguration] = []
    private(set) var esito: FiscalOutcome?
    private(set) var inCorso = false
    var avviso: String?

    private let devices: any HardwareAdminData
    private let registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)

    init(
        devices: any HardwareAdminData,
        registro: @escaping @MainActor ([DeviceConfiguration]) async -> HardwareHub
            = { await HardwareComposer.buildRegistry(from: $0) }
    ) {
        self.devices = devices
        self.registro = registro
    }

    /// Il registratore fiscale configurato, se c'è.
    var registratore: DeviceConfiguration? {
        dispositivi.first { $0.kind == "fiscal_register" }
    }

    func carica() async {
        dispositivi = (try? await devices.active()) ?? []
    }

    func interroga() async {
        inCorso = true
        defer { inCorso = false }
        avviso = nil
        let hub = await registro(dispositivi)
        guard await hub.hasDevice(role: .fiscal) else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        do {
            esito = try await hub.transmissionReport()
        } catch {
            avviso = error.messaggioPerOperatore
        }
    }
}
