import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem
import EMFiscalIT
import EMHardwareKit

/// Rapporto X e chiusura giornaliera dal registratore telematico, come stato
/// che si può guidare.
///
/// Fino alla 0.1 la giornata si chiudeva dal pannello della RT: l'app sapeva
/// leggere l'esito dell'invio dei corrispettivi ma non sapeva provocarlo. La
/// chiusura è un obbligo di legge ed è il momento in cui i corrispettivi
/// partono per l'Agenzia delle Entrate.
///
/// **Cosa non fa.** Dopo la chiusura non timbra l'esito sui documenti: la RT
/// trasmette in differita, e una domanda fatta subito leggerebbe l'esito
/// dell'invio *precedente*, che timbrato su oggi direbbe il falso. L'esito si
/// verifica dopo, da Documenti ▸ Verifica invio.
///
/// **Cosa annota.** La chiusura e i documenti che ha portato via, che è ciò su
/// cui la verifica scriverà l'esito. Se la RT chiude ma l'annotazione non arriva,
/// si ritenta quella: mai la chiusura.
@Observable
@MainActor
final class ChiusuraGiornataModel {
    /// L'operazione in corso, se ce n'è una.
    enum Operazione: Equatable {
        case rapportoX, chiusura, annotazione
    }

    /// Una chiusura fatta dalla RT che il database non conosce ancora.
    private struct DaAnnotare {
        let id = UUID()
        let quando: Date
        let dalPannello: Bool
    }

    private(set) var capacita: Set<HardwareCapability> = []
    private(set) var caricato = false
    private(set) var inCorso: Operazione?
    /// L'ultima chiusura riuscita in questa sessione.
    private(set) var ultimaChiusura: Date?
    var messaggio: String?
    var errore: String?

    private var daAnnotare: DaAnnotare?

    private let devices: any HardwareAdminData
    private let documenti: any FiscalDocumentData
    private let registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)
    private let adesso: @Sendable () -> Date
    private var hub: HardwareHub?

    init(
        devices: any HardwareAdminData,
        documenti: any FiscalDocumentData,
        registro: @escaping @MainActor ([DeviceConfiguration]) async -> HardwareHub
            = { await HardwareComposer.buildRegistry(from: $0) },
        adesso: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.devices = devices
        self.documenti = documenti
        self.registro = registro
        self.adesso = adesso
    }

    /// C'è un registratore che sa chiudere la giornata.
    var puoChiudere: Bool { capacita.contains(.fiscalDailyClose) && !annotazioneInSospeso }

    /// La RT ha chiuso, ma il database non lo sa ancora.
    var annotazioneInSospeso: Bool { daAnnotare != nil }

    /// Il registratore sa stampare il rapporto X.
    var puoStampareX: Bool { capacita.contains(.fiscalInterimReport) }

    /// Legge i dispositivi e cosa sa fare il registratore fiscale.
    func carica() async {
        defer { caricato = true }
        guard let rows = try? await devices.active() else {
            errore = String(localized: "Dispositivi non raggiungibili.")
            return
        }
        let hub = await registro(rows)
        self.hub = hub
        capacita = await hub.capabilities(role: .fiscal)
    }

    /// Stampa il rapporto X: i totali della giornata, senza chiuderla.
    func rapportoX() async {
        await esegui(.rapportoX) { hub in
            try await hub.interimReport()
            return String(localized: "Rapporto X stampato. La giornata resta aperta.")
        }
    }

    /// Chiude la giornata fiscale sulla RT, che trasmette i corrispettivi.
    ///
    /// Non si torna indietro: la conferma la chiede la vista, qui si esegue.
    func chiusura() async {
        // Chiudere di nuovo stamperebbe una seconda Z: prima si annota la prima.
        guard daAnnotare == nil else { return }
        await esegui(.chiusura) { hub in
            try await hub.dailyClose()
            daAnnotare = DaAnnotare(quando: adesso(), dalPannello: false)
            return Self.chiusa
        }
        guard let daAnnotare else { return }
        ultimaChiusura = daAnnotare.quando
        await annota(daAnnotare)
    }

    /// Annota una giornata chiusa dal pannello della RT, o riprova ad annotare
    /// quella appena chiusa da qui. Alla RT non manda niente.
    func annotaChiusura() async {
        guard inCorso == nil else { return }
        messaggio = nil
        errore = nil
        await annota(daAnnotare ?? DaAnnotare(quando: adesso(), dalPannello: true))
    }

    private func annota(_ chiusura: DaAnnotare) async {
        inCorso = .annotazione
        defer { inCorso = nil }
        daAnnotare = chiusura
        do {
            let quanti = try await documenti.recordClosing(
                id: chiusura.id, secondsAgo: max(0, Int(adesso().timeIntervalSince(chiusura.quando))),
                fromPanel: chiusura.dalPannello)
            daAnnotare = nil
            guard quanti > 0 || !chiusura.dalPannello else {
                messaggio = String(localized: "Non c'erano documenti da chiudere: la chiusura era già annotata.")
                return
            }
            ultimaChiusura = chiusura.quando
            messaggio = Self.chiusa
        } catch {
            messaggio = nil
            errore = String(localized: """
                La RT ha chiuso, ma l'app non è riuscita ad annotarlo. Tocca «Annota \
                la chiusura» appena torna la rete: non chiudere di nuovo.
                """)
        }
    }

    private static var chiusa: String {
        String(localized: """
            Giornata chiusa. La RT trasmette i corrispettivi in differita: \
            controlla l'esito fra qualche minuto da Documenti, con «Verifica invio».
            """)
    }

    private func esegui(_ operazione: Operazione,
                        _ corpo: (HardwareHub) async throws -> String) async {
        // Due tocchi ravvicinati non devono diventare due chiusure.
        guard inCorso == nil else { return }
        inCorso = operazione
        defer { inCorso = nil }
        messaggio = nil
        errore = nil
        if hub == nil { await carica() }
        guard let hub, !capacita.isEmpty else {
            if errore == nil {
                errore = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            }
            return
        }
        do {
            messaggio = try await corpo(hub)
        } catch {
            errore = error.messaggioPerOperatore
        }
    }
}
