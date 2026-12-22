import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem
import EMFiscalIT
import EMHardwareKit

/// I dispositivi della postazione, come stato che si può guidare.
///
/// Quel che c'è di deciso qui: una lettura fallita **non** azzera l'elenco, e
/// una prova di stampa passa dall'hub invece di prendersi il driver.
@Observable
@MainActor
final class HardwareAdminModel {
    private(set) var dispositivi: [DeviceConfiguration]
    private(set) var stato: [String: HardwareStatus]
    private(set) var inCorso = false
    var avviso: String?

    private let devices: any HardwareAdminData
    private let registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)

    init(
        devices: any HardwareAdminData,
        dispositivi: [DeviceConfiguration] = [],
        stato: [String: HardwareStatus] = [:],
        avviso: String? = nil,
        registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)? = nil
    ) {
        self.devices = devices
        self.dispositivi = dispositivi
        self.stato = stato
        self.avviso = avviso
        self.registro = registro ?? { rows in
            await HardwareComposer.buildRegistry(from: rows, online: devices.online.map { .init(servizio: $0) })
        }
    }

    /// Quelli che la postazione userebbe: una RT dismessa accanto a quella nuova
    /// prenderebbe il suo posto.
    private var inServizio: [DeviceConfiguration] { dispositivi.filter(\.active) }

    /// Dove si prova una stampante: il suo reparto, o i preconti.
    static func destinazione(_ row: DeviceConfiguration) -> String? {
        row.department ?? (row.printsBill ? HardwareComposer.preconti : nil)
    }

    /// Modello, indirizzo e compiti, su una riga: chi fa i preconti e chi apre il
    /// cassetto si deve vedere senza aprire ogni scheda.
    static func descrizione(_ row: DeviceConfiguration) -> String {
        [
            CatalogoModelli.modello(row.model)?.titolo ?? DispositivoEditorModel.modello(row.driver),
            HardwareComposer.fornitoriOnline.contains(row.driver) ? nil : row.host, row.department,
            row.printsBill ? String(localized: "preconti") : nil,
            row.opensDrawer ? String(localized: "cassetto") : nil,
            row.active ? nil : String(localized: "fuori servizio"),
        ].compactMap(\.self).joined(separator: " · ")
    }

    /// Lo stato di un dispositivo dopo la verifica, se è stato interrogato.
    func stato(di row: DeviceConfiguration) -> HardwareStatus? {
        guard row.active else { return nil }
        return switch row.kind {
        case "receipt_printer": Self.destinazione(row).flatMap { stato[$0] }
        case "fiscal_register": stato[HardwareRole.fiscal.rawValue]
        case "payment_terminal": HardwareComposer.idTerminale(row).flatMap { stato[$0.rawValue] }
        default: nil
        }
    }

    /// Le stampanti di scontrini fra i dispositivi configurati.
    var stampanti: [DeviceConfiguration] {
        dispositivi.filter { $0.kind == "receipt_printer" }
    }

    /// `true` se c'è un registratore fiscale configurato.
    var haRegistratoreFiscale: Bool {
        dispositivi.contains { $0.kind == "fiscal_register" }
    }

    /// Ricarica **tutti** i dispositivi, dismessi compresi: chi amministra deve
    /// poter rimettere in servizio una stampante messa da parte.
    ///
    /// Se la lettura fallisce si tiene la lista attuale: azzerarla a ogni errore
    /// di rete toglierebbe dallo schermo i dispositivi già noti.
    func ricarica() async {
        if let configurations = try? await devices.all() {
            dispositivi = configurations
        }
    }

    /// Interroga **tutti** i dispositivi e riporta quello che hanno detto.
    ///
    /// Prima era `allHealth()`, che interrogava solo le stampanti e — per via
    /// del dispatch statico di `checkHealth()` — rispondeva «ok» senza mandare
    /// un pacchetto.
    func verificaStato() async {
        inCorso = true
        defer { inCorso = false }
        let snapshot = await registro(inServizio).diagnosticSnapshot()
        stato = Dictionary(
            snapshot.entries.map { entry in
                // I terminali possono essere più d'uno: si ritrovano per nome.
                (entry.role == .payment ? entry.id.rawValue : entry.key ?? entry.role.rawValue, entry.status)
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    func provaDiStampa(reparto: String, nome: String) async {
        inCorso = true
        defer { inCorso = false }
        do {
            // Attraverso l'hub, non prendendo il driver e usandolo: l'accessore
            // restituisce il driver *fuori* dalla corsia seriale, e una prova di
            // stampa lanciata mentre parte una comanda intreccerebbe le due.
            try await registro(inServizio).print(
                PrintDocument(
                    title: "PROVA DI STAMPA",
                    subtitle: nome,
                    lines: [.init(text: "Se leggi questo, la stampante e' collegata.")]
                ),
                department: reparto
            )
            avviso = String(localized: "Stampa inviata a \(nome).")
        } catch {
            avviso = error.messaggioPerOperatore
        }
    }
}
