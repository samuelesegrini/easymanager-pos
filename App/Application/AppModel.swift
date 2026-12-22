import Foundation
import Observation
import EMCore
import EMCoreDomain
import EMOrderTaking

/// Lo stato di primo livello dell'app: quale schermata mostrare e come ci si autentica.
///
/// Guida `RootView` attraverso una macchina a stati con quattro ``Phase``:
/// caricamento, configurazione postazione, blocco con PIN e operatività. La
/// postazione si accredita una volta (email/password); poi ogni persona sblocca
/// il proprio turno con il PIN, verificato lato server da `PinService`.
@Observable
@MainActor
final class AppModel {
    enum OrderDeliveryState: Equatable {
        case unknown
        case ready(pending: Int)
        case failed(code: String)
    }

    /// La fase corrente dell'app, che determina la schermata mostrata.
    enum Phase: Equatable {
        /// Avvio: si sta ripristinando la sessione.
        case loading
        /// Nessuna sessione: va configurata la postazione.
        case needsSetup
        /// Postazione nota: serve il PIN di una persona per operare.
        case locked(Station)
        /// Operativa: postazione e persona autenticate.
        case ready(Station, Staff)
    }

    /// La fase corrente; la cambiano i metodi di questo modello. A ogni cambio
    /// attribuisce le metriche allo stato (no-op prima di iOS 27, vedi ``Metrics``).
    private(set) var phase: Phase = .loading {
        didSet { Metrics.report(phase.metricState) }
    }
    /// L'ultimo errore da mostrare, `nil` se l'ultima operazione è riuscita.
    var lastError: String?

    /// Il progetto con cui lavora questo modello, deciso quando nasce.
    let ambiente: Ambiente
    /// La sessione di postazione: l'unica cosa che questo modello autentica.
    let session: any AppSession
    /// Le dipendenze strette che lo shell distribuisce alle sezioni.
    let data: AppData
    /// One durable submission pipeline shared by Sala and counter sales.
    let orderDelivery: OrderDelivery
    /// Host-owned replay health, visible regardless of the current role/screen.
    private(set) var orderDeliveryState: OrderDeliveryState = .unknown
    private(set) var orderDeliveryIncidents: [OrderOutboxIncident] = []
    private(set) var orderDeliveryOutcomes: [DeliveryOutcome] = []

    /// `true` quando la postazione lavora con ciò che ricorda, perché l'ultima
    /// chiamata al server non è arrivata.
    private(set) var isOffline = false
    /// Chi è entrato senza rete, col PIN da ripetere al server appena risponde:
    /// è il server ad aprire il turno. Solo in memoria, mai su disco.
    private var pendingShift: (staffID: UUID, pin: String)?
    private var isReconnecting = false
    /// La versione che il database chiede, se questa app è più vecchia.
    ///
    /// Avvisa e non blocca: un iPad fermato a metà servizio fa più danno di una
    /// schermata che non funziona.
    private(set) var requiredVersion: AppVersion?
    private let version: AppVersion?
    private let offline: OfflineAccess?
    /// La carta delle comande partite in ritardo; `nil` dove non si stampa.
    private let carta: CartaReparto?
    /// Le righe già passate di qui: due riconsegne sovrapposte ricevono lo
    /// stesso rapporto, e il reparto non deve avere due biglietti.
    private var righeStampate: Set<UUID> = []
    /// Cosa è successo alle comande in coda che qualcuno deve sapere.
    private(set) var avvisiCoda: [String] = []

    /// Creates the model from dependencies the host has already composed.
    init(
        session: any AppSession,
        orderDelivery: OrderDelivery,
        data: AppData,
        offline: OfflineAccess? = nil,
        carta: CartaReparto? = nil,
        version: AppVersion? = AppModel.installedVersion,
        ambiente: Ambiente = .locale
    ) {
        self.ambiente = ambiente
        self.version = version
        self.carta = carta
        self.offline = offline
        self.session = session
        self.orderDelivery = orderDelivery
        self.data = data
    }

    /// Compone il modello vivo: un solo client alla volta, costruito qui.
    ///
    /// La configurazione non valida resta un errore del processo ospite —
    /// EMCore la riporta, l'app decide che è fatale.
    static func live(
        ambiente: Ambiente = .corrente
    ) -> AppModel {
        let configuration = EMCoreHostConfiguration.resolve(ambiente: ambiente)
        let client: EMCoreClient
        do {
            client = try EMCoreClient.live(configuration: configuration)
        } catch {
            preconditionFailure("Configurazione EMCore non valida: \(error)")
        }
        let data = AppData(client: client, cache: FileCache.app(ambiente))
        return AppModel(
            session: EMCoreAppSession(session: client.station),
            orderDelivery: .live(orders: client.orders, ambiente: ambiente),
            data: data,
            offline: .live(ambiente: ambiente),
            carta: .live(devices: data.hardware),
            ambiente: ambiente
        )
    }

    /// Ripristina la sessione all'avvio: porta a ``Phase/locked(_:)`` se c'è una
    /// postazione, altrimenti a ``Phase/needsSetup``.
    ///
    /// Se è solo il server a non rispondere vale la postazione ricordata:
    /// chiedere email e password a un cameriere perché è caduta la rete
    /// fermerebbe il servizio.
    func start() async {
        // Gira una volta sola, al primo caricamento: se la fase è già stata
        // decisa (login, PIN, o una preview che la inietta) non la sovrascrive.
        guard phase == .loading else { return }
        do {
            let station = try await session.restore()
            offline?.remember(station)
            phase = .locked(station)
            await repairOrderDelivery()
            await checkVersion()
        } catch {
            if case .unavailable = error, let station = offline?.station {
                isOffline = true
                phase = .locked(station)
            } else {
                phase = .needsSetup
            }
        }
    }

    /// Accredita la postazione con email e password, portandola a ``Phase/locked(_:)``.
    /// - Parameters:
    ///   - email: L'email della postazione.
    ///   - password: La password della postazione.
    func configure(email: String, password: String) async {
        do {
            let station = try await session.configure(
                StationCredentials(email: email, password: password)
            )
            lastError = nil
            isOffline = false
            offline?.remember(station)
            phase = .locked(station)
            await repairOrderDelivery()
            await checkVersion()
        } catch {
            lastError = "Accesso postazione fallito: \(error.displayMessage)"
        }
    }

    /// La versione scritta nel bundle, `nil` se non è leggibile.
    nonisolated static var installedVersion: AppVersion? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .flatMap(AppVersion.init)
    }

    /// Chiede al database quale versione regge, all'avvio e a ogni PIN: un iPad
    /// fisso in sala può restare acceso per settimane senza ripartire.
    ///
    /// Se la risposta non arriva resta quello che si sapeva: non è questo il
    /// controllo che deve fermare qualcuno senza rete.
    private func checkVersion() async {
        guard let version, let minimum = try? await session.minimumAppVersion() else { return }
        requiredVersion = version < minimum ? minimum : nil
    }

    /// Rilegge la postazione dal server e la rimette nella fase corrente.
    ///
    /// Serve dopo aver cambiato le impostazioni di avviso: la `Station` viaggia
    /// dentro `phase`, e senza rileggerla lo shell continuerebbe a iniettare
    /// nell'ambiente i valori di prima.
    func reloadStation() async {
        do {
            let station = try await session.restore()
            offline?.remember(station)
            updateStation(station)
        } catch {
            lastError = "Postazione non riletta: \(error.displayMessage)"
        }
    }

    /// Sblocca il turno di una persona verificandone il PIN, portando a ``Phase/ready(_:_:)``.
    ///
    /// Ha effetto solo dalla fase ``Phase/locked(_:)``. Un PIN errato aggiorna
    /// ``lastError`` senza cambiare fase.
    /// - Parameters:
    ///   - staff: La persona che sta sbloccando.
    ///   - pin: Il PIN digitato.
    func unlock(staff: Staff, pin: String) async {
        guard case .locked(let station) = phase else { return }
        do {
            if try await session.verifyPIN(staffID: staff.id, pin: pin) {
                offline?.accept(pin: pin, staffID: staff.id)
                isOffline = false
                lastError = nil
                phase = .ready(station, staff)
                await checkVersion()
            } else {
                offline?.reject(pin: pin, staffID: staff.id)
                lastError = "PIN errato"
            }
        } catch {
            guard case .unavailable = error, let offline else {
                lastError = "Verifica PIN fallita: \(error.displayMessage)"
                return
            }
            isOffline = true
            switch offline.verify(pin: pin, staffID: staff.id) {
            case .accepted:
                pendingShift = (staff.id, pin)
                lastError = nil
                phase = .ready(station, staff)
            case .wrongPIN:
                lastError = "PIN errato"
            case .needsNetwork:
                lastError = "Senza rete entra solo chi ha già usato il PIN su questa postazione nelle ultime 16 ore."
            }
        }
    }

    /// Ritenta quello che la rete ha lasciato in sospeso: la postazione, il
    /// turno aperto senza server, le comande in coda.
    ///
    /// Lo chiama `RootView` a intervalli. Prima la coda ripartiva solo tornando
    /// nell'app: con l'iPad fisso in sala poteva non ripartire mai.
    func reconnect() async {
        guard !isReconnecting else { return }
        switch phase {
        case .loading, .needsSetup: return
        case .locked, .ready: break
        }
        isReconnecting = true
        defer { isReconnecting = false }

        if isOffline {
            do {
                let station = try await session.restore()
                offline?.remember(station)
                updateStation(station)
                try await openPendingShift()
                isOffline = false
            } catch {
                // Ancora senza rete: si riprova al prossimo giro. Ogni altro
                // errore non è la rete, e lo dirà l'operazione che lo incontra.
                if case .unavailable = error { return }
                isOffline = false
            }
        }
        // La coda si rilegge ogni volta: una comanda può esserci entrata dopo
        // l'ultimo giro. `nil` è una coda illeggibile, e lo deve dire il giro.
        if (try? await orderDelivery.pendingCount()) != 0 { await repairOrderDelivery() }
    }

    /// Apre sul server il turno di chi è entrato senza rete.
    ///
    /// Se nel frattempo il PIN è cambiato, o la persona non lavora più qui, la
    /// postazione si blocca.
    private func openPendingShift() async throws(AdminDataFailure) {
        guard let shift = pendingShift else { return }
        let accepted = try await session.verifyPIN(staffID: shift.staffID, pin: shift.pin)
        // Mentre il server rispondeva qualcuno può avere bloccato o essere
        // entrato al posto suo: il turno da aprire non è più questo.
        guard pendingShift?.staffID == shift.staffID, case .ready(let station, _) = phase else {
            return
        }
        pendingShift = nil
        if accepted {
            offline?.accept(pin: shift.pin, staffID: shift.staffID)
        } else {
            offline?.reject(pin: shift.pin, staffID: shift.staffID)
            lastError = "Il PIN non è più valido: entra di nuovo."
            phase = .locked(station)
        }
    }

    private func updateStation(_ station: Station) {
        switch phase {
        case .locked: phase = .locked(station)
        case .ready(_, let staff): phase = .ready(station, staff)
        case .loading, .needsSetup: break
        }
    }

    /// Riblocca la postazione a fine turno, tornando a ``Phase/locked(_:)``.
    ///
    /// La postazione si blocca subito; il turno lato server si chiude dietro.
    /// Se la chiusura non arriva (rete giù) non si trattiene nessuno: il
    /// prossimo PIN chiude comunque il turno di prima, e dopo sedici ore il
    /// server non lo considera più.
    func lock() {
        guard case .ready(let station, _) = phase else { return }
        phase = .locked(station)
        pendingShift = nil
        let session = session
        Task { try? await session.endShift() }
    }

    /// Torna alla configurazione per entrare con un'altra postazione.
    ///
    /// Solo nell'ambiente di prova, dove una persona sola le guarda tutte: un
    /// iPad del locale non deve potersi scollegare per sbaglio in servizio.
    func cambiaPostazione() {
        guard ambiente == .prova, case .locked = phase else { return }
        lastError = nil
        phase = .needsSetup
    }

    /// Restores or retries the durable order pipeline at the executable
    /// lifecycle boundary, independent of which role screen is open.
    func repairOrderDelivery() async {
        let report: OrderDrainReport
        do {
            report = try await orderDelivery.drain()
        } catch {
            orderDeliveryState = .failed(code: error.diagnosticCode)
            return
        }

        orderDeliveryOutcomes = report.outcomes
        await racconta(report.outcomes)
        for incident in report.incidents where !orderDeliveryIncidents.contains(incident) {
            orderDeliveryIncidents.append(incident)
        }

        do {
            orderDeliveryState = .ready(pending: try await orderDelivery.pendingCount())
        } catch {
            orderDeliveryState = .failed(code: error.diagnosticCode)
        }
    }

    func acknowledgeOrderDeliveryIncidents() {
        orderDeliveryIncidents.removeAll()
    }

    func dimenticaAvvisiCoda() {
        avvisiCoda.removeAll()
    }

    /// Porta in cucina le comande uscite dalla coda, e dice quali non ce l'hanno
    /// fatta.
    ///
    /// Chi invia stampa solo alla conferma del server: una comanda partita in
    /// ritardo arrivava sullo schermo della cucina ma mai sulla sua stampante, e
    /// un rifiuto si perdeva senza che nessuno lo vedesse.
    private func racconta(_ outcomes: [DeliveryOutcome]) async {
        for outcome in outcomes {
            switch outcome {
            case .delivered(let receipt), .deliveredPendingCleanup(let receipt, _):
                await stampaInRitardo(receipt)
            case .queued:
                isOffline = true
            case .rejected(let rejection):
                avvisiCoda.append(String(localized: """
                    Una comanda in coda è stata rifiutata (\(rejection.code)): non è stata salvata, va ribattuta.
                    """))
            }
        }
    }

    private func stampaInRitardo(_ receipt: OrderSubmissionReceipt) async {
        let nuove = receipt.lines.filter { righeStampate.insert($0.id).inserted }
        guard let carta, !nuove.isEmpty else { return }
        let tavolo = (try? await data.floor.openTables())?
            .first { $0.orderId == receipt.orderID }?.name ?? "?"
        let biglietti = OrderPrintBuilder.jobs(
            tableName: tavolo,
            waiter: "IN RITARDO",
            time: SalaFlowModel.hhmm(.now, timeZone: .current),
            lines: nuove
        )
        let mancati = await carta.stampa(biglietti.sorted { $0.key < $1.key }.map(\.value))
        guard !mancati.isEmpty else { return }
        avvisiCoda.append(String(localized: """
            La comanda del tavolo \(tavolo) è salvata, ma non stampata: avvisa \(mancati.joined(separator: ", ")).
            """))
    }
}

private extension OrderDeliveryFailure {
    var diagnosticCode: String {
        switch self {
        case .invalidInput(let code): code
        case .localDurability(let failure): failure.diagnosticCode
        }
    }
}

extension AppModel.Phase {
    /// Lo stato grossolano corrispondente, per l'attribuzione delle metriche.
    var metricState: AppState {
        switch self {
        case .loading: .loading
        case .needsSetup: .setup
        case .locked: .locked
        case .ready: .ready
        }
    }
}

#if DEBUG
extension AppModel {
    /// Modello fermo in una fase precisa per le preview. Sta in questo file
    /// perché il setter di `phase` è privato al file.
    static func preview(
        _ phase: Phase, error: String? = nil, ambiente: Ambiente = .locale
    ) -> AppModel {
        let m = AppModel(
            session: PreviewStationSession(),
            orderDelivery: .preview,
            data: .preview,
            ambiente: ambiente
        )
        m.phase = phase
        m.lastError = error
        return m
    }
}
#endif
