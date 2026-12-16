import Foundation
import Observation
import EMCoreDomain
import EMFiscalIT
import EMHardwareKit

/// Il registro dei documenti fiscali, come stato che si può guidare.
///
/// La verifica dell'invio è la parte che conta: interroga la RT, converte
/// l'esito con la stessa conversione che usa la cassa quando batte, e timbra
/// una **giornata** — perché la trasmissione dei corrispettivi è per giornata,
/// non per scontrino.
@Observable
@MainActor
final class DocumentiModel {
    /// Quanto indietro guardare.
    enum Periodo: String, CaseIterable, Identifiable {
        case oggi, settimana, mese
        var id: Self { self }
        var titolo: String {
            switch self {
            case .oggi: String(localized: "Oggi")
            case .settimana: String(localized: "Settimana")
            case .mese: String(localized: "Mese")
            }
        }
    }

    var periodo: Periodo = .oggi
    private(set) var documenti: [FiscalDocument] = []
    private(set) var caricamento = false
    var avviso: String?

    private let fiscalLedger: any FiscalDocumentData
    private let devices: any HardwareAdminData
    private let registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)
    private let adesso: @Sendable () -> Date

    init(
        fiscalLedger: any FiscalDocumentData,
        devices: any HardwareAdminData,
        registro: @escaping @MainActor ([DeviceConfiguration]) async -> HardwareHub
            = { await HardwareComposer.buildRegistry(from: $0) },
        adesso: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fiscalLedger = fiscalLedger
        self.devices = devices
        self.registro = registro
        self.adesso = adesso
    }

    /// Quanti documenti la RT ha rifiutato di trasmettere.
    var inErrore: Int {
        documenti.count { $0.transmissionStatus == .errore }
    }

    /// L'intervallo di giornate fiscali coperto da un periodo.
    ///
    /// `nonisolated` e con l'istante passato da fuori: così è una funzione pura,
    /// provabile senza montare niente e senza dipendere da che ora è.
    /// - Parameters:
    ///   - periodo: Quanto indietro guardare.
    ///   - now: L'istante di riferimento.
    /// - Returns: La prima e l'ultima giornata da includere.
    nonisolated static func intervallo(_ periodo: Periodo, from now: Date) -> (Date, Date) {
        let cal = Calendar.current
        let fine = cal.startOfDay(for: now)
        let giorniIndietro: Int = switch periodo {
        case .oggi: 0
        case .settimana: 6
        case .mese: 29
        }
        return (cal.date(byAdding: .day, value: -giorniIndietro, to: fine) ?? fine, fine)
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        let (da, a) = Self.intervallo(periodo, from: adesso())
        documenti = (try? await fiscalLedger.documents(from: da, to: a)) ?? []
    }

    /// Chiede alla RT com'è andato l'ultimo invio e lo timbra sui documenti di
    /// oggi.
    func verificaInvio() async {
        caricamento = true
        defer { caricamento = false }
        guard let rows = try? await devices.active() else {
            avviso = String(localized: "Dispositivi non raggiungibili.")
            return
        }
        let hub = await registro(rows)
        guard await hub.hasDevice(role: .fiscal) else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        do {
            // Come è andata la trasmissione lo dice la RT, con la stessa
            // conversione che usa la cassa quando batte: uno stato che la RT non
            // sa nominare è `.sconosciuto`, e non un default scelto qui.
            let esito = try await hub.transmissionReport()
            let stato = TransmissionStatus(esito.transmission)
            let quanti = try await fiscalLedger.setTransmission(
                day: adesso(), status: stato, detail: esito.transmissionDetail, raw: esito.rawResponse
            )
            avviso = stato == .sconosciuto
                ? String(localized: """
                    La RT non ha riportato un esito interpretabile: \(quanti) documenti \
                    restano da verificare.
                    """)
                : String(localized: "\(quanti) documenti verificati.")
            await carica()
        } catch {
            avviso = error.messaggioPerOperatore
        }
    }
}
