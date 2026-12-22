import Foundation
import Observation
import EMCoreDomain
import EMFiscalIT
import EMHardwareKit

/// Il registro dei documenti fiscali, come stato che si può guidare.
///
/// La verifica dell'invio è la parte che conta: interroga la RT, converte
/// l'esito con la stessa conversione che usa la cassa quando batte, e timbra
/// l'ultima **chiusura** — perché la RT trasmette i corrispettivi quando chiude,
/// non scontrino per scontrino.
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

    /// Chiede alla RT com'è andato l'ultimo invio e lo scrive sull'ultima
    /// chiusura.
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
            let chiusure = try await fiscalLedger.latestClosings(limit: 2)
            guard let chiusura = chiusure.first else {
                avviso = String(localized: """
                    Non risulta nessuna chiusura. L'invio si verifica dopo aver chiuso \
                    la giornata.
                    """)
                return
            }
            guard chiusura.transmissionStatus != .ok else {
                avviso = String(localized: """
                    L'ultima chiusura, \(Self.quando(chiusura)), risulta già trasmessa.
                    """)
                return
            }
            let esito = try await hub.transmissionReport()
            let letto = Self.leggi(esito, chiusura: chiusura, precedente: chiusure.dropFirst().first)
            let quanti = try await fiscalLedger.setTransmission(
                closingID: chiusura.id, status: letto.stato, detail: letto.dettaglio, raw: esito.rawResponse
            )
            avviso = switch letto.stato {
            case .ok:
                String(localized: "Chiusura \(Self.quando(chiusura)): inviata, \(quanti) documenti.")
            case .errore:
                String(localized: "Chiusura \(Self.quando(chiusura)): invio non riuscito, \(quanti) documenti.")
            case .sconosciuto:
                letto.dettaglio ?? String(localized: """
                    La RT non ha riportato un esito interpretabile: \(quanti) documenti \
                    restano da verificare.
                    """)
            }
            await carica()
        } catch {
            avviso = error.messaggioPerOperatore
        }
    }

    /// Che cosa dice, di una chiusura, l'esito dell'ultimo invio.
    ///
    /// La RT trasmette in differita e risponde sull'**ultimo** invio, che può
    /// essere quello della chiusura prima. Un «ok» vale solo se la data dimostra
    /// che è di questa; nel dubbio resta sconosciuto, con il motivo. Un errore
    /// senza data invece si segnala: un allarme di troppo si controlla, uno
    /// mancato no.
    /// - Parameters:
    ///   - esito: La risposta della RT.
    ///   - chiusura: L'ultima chiusura annotata.
    ///   - precedente: Quella prima, se c'è.
    nonisolated static func leggi(
        _ esito: FiscalOutcome, chiusura: FiscalClosing, precedente: FiscalClosing?
    ) -> (stato: TransmissionStatus, dettaglio: String?) {
        let stato = TransmissionStatus(esito.transmission)
        guard stato != .sconosciuto else { return (.sconosciuto, esito.transmissionDetail) }
        // `aaaa-mm-gg` nel fuso del locale: si confrontano come testo.
        let giorno = FiscalDocument.day(chiusura.closedAt)
        guard let invio = esito.transmissionDate.map(FiscalDocument.day) else {
            return stato == .errore ? (.errore, esito.transmissionDetail) : (.sconosciuto, String(localized: """
                La RT dice che l'ultimo invio è riuscito, ma non di che giorno è: \
                controllalo sul registratore.
                """))
        }
        if invio < giorno {
            return (.sconosciuto, String(localized: """
                La RT non ha ancora trasmesso questa chiusura. Riprova fra qualche minuto.
                """))
        }
        if stato == .ok, invio == giorno, let precedente, FiscalDocument.day(precedente.closedAt) == giorno {
            return (.sconosciuto, String(localized: """
                Nello stesso giorno risultano due chiusure, e la RT non dice a quale si riferisce \
                l'ultimo invio: controllalo sul registratore.
                """))
        }
        return (stato, esito.transmissionDetail)
    }

    private nonisolated static func quando(_ chiusura: FiscalClosing) -> String {
        chiusura.closedAt.formatted(.dateTime.day().month().hour().minute())
    }
}
