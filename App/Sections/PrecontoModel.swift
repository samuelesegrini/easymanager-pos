import Foundation
import Observation
import EMCoreDomain
import EMHardwareKit

/// Il gesto «porta il conto»: legge, stampa, e segna il tavolo sulla mappa.
///
/// Lo fa la sala come la cassa, e non serve il permesso di incassare.
@Observable
@MainActor
final class PrecontoModel {
    private(set) var inCorso = false
    /// Cosa dire a chi ha chiesto la stampa, riuscita o no.
    var esito: String?

    private let data: any PrecontoData
    private let devices: any HardwareAdminData
    private let registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)
    private let adesso: @Sendable () -> Date

    init(
        data: any PrecontoData,
        devices: any HardwareAdminData,
        registro: @escaping @MainActor ([DeviceConfiguration]) async -> HardwareHub
            = { await HardwareComposer.buildRegistry(from: $0) },
        adesso: @escaping @Sendable () -> Date = Date.init
    ) {
        self.data = data
        self.devices = devices
        self.registro = registro
        self.adesso = adesso
    }

    /// Prima la carta e poi la mappa: un tavolo segnato «conto chiesto» senza il
    /// foglio in mano è un tavolo che nessuno va a servire.
    @discardableResult
    func stampa(orderID: UUID, tavolo: String) async -> Bool {
        guard !inCorso else { return false }
        inCorso = true
        defer { inCorso = false }

        let documento: PrintDocument
        let rows: [DeviceConfiguration]
        do {
            rows = try await devices.active()
            guard rows.contains(where: \.printsBill) else {
                esito = String(localized: "Nessuna stampante per i preconti: sceglila in Hardware.")
                return false
            }
            let bill = try await data.conto(orderID: orderID)
            guard !bill.lines.isEmpty else {
                esito = String(localized: "Il conto è vuoto: non c'è niente da stampare.")
                return false
            }
            // Senza nome e messaggio il preconto è lo stesso un preconto.
            let locale = (try? await data.impostazioni()) ?? VenueSettings()
            documento = Preconto.documento(bill, tavolo: tavolo, locale: locale, ora: adesso())
        } catch {
            esito = String(localized: "Preconto non stampato: \(error.displayMessage)")
            return false
        }
        do {
            try await registro(rows).print(documento, department: HardwareComposer.preconti)
        } catch {
            esito = String(localized: "Preconto non stampato: \(error.messaggioPerOperatore)")
            return false
        }
        do {
            try await data.segnaChiesto(orderID: orderID)
            esito = String(localized: "Preconto stampato per il tavolo \(tavolo).")
        } catch {
            esito = String(localized: "Preconto stampato, ma il tavolo non risulta sulla mappa: \(error.displayMessage)")
        }
        return true
    }
}
