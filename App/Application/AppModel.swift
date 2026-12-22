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

    /// Creates the model from dependencies the host has already composed.
    init(
        session: any AppSession,
        orderDelivery: OrderDelivery,
        data: AppData
    ) {
        self.session = session
        self.orderDelivery = orderDelivery
        self.data = data
    }

    /// Compone il modello vivo: un solo client per processo, costruito qui.
    ///
    /// La configurazione non valida resta un errore del processo ospite —
    /// EMCore la riporta, l'app decide che è fatale.
    static func live(
        configuration: EMCoreConfiguration = EMCoreHostConfiguration.resolve()
    ) -> AppModel {
        let client: EMCoreClient
        do {
            client = try EMCoreClient.live(configuration: configuration)
        } catch {
            preconditionFailure("Configurazione EMCore non valida: \(error)")
        }
        return AppModel(
            session: EMCoreAppSession(session: client.station),
            orderDelivery: .live(orders: client.orders),
            data: AppData(client: client)
        )
    }

    /// Ripristina la sessione all'avvio: porta a ``Phase/locked(_:)`` se c'è una
    /// postazione, altrimenti a ``Phase/needsSetup``.
    func start() async {
        // Gira una volta sola, al primo caricamento: se la fase è già stata
        // decisa (login, PIN, o una preview che la inietta) non la sovrascrive.
        guard phase == .loading else { return }
        do {
            let station = try await session.restore()
            phase = .locked(station)
            await repairOrderDelivery()
        } catch {
            phase = .needsSetup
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
            phase = .locked(station)
            await repairOrderDelivery()
        } catch {
            lastError = "Accesso postazione fallito: \(error.displayMessage)"
        }
    }

    /// Rilegge la postazione dal server e la rimette nella fase corrente.
    ///
    /// Serve dopo aver cambiato le impostazioni di avviso: la `Station` viaggia
    /// dentro `phase`, e senza rileggerla lo shell continuerebbe a iniettare
    /// nell'ambiente i valori di prima.
    func reloadStation() async {
        do {
            let station = try await session.restore()
            switch phase {
            case .locked: phase = .locked(station)
            case .ready(_, let staff): phase = .ready(station, staff)
            default: break
            }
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
                lastError = nil
                phase = .ready(station, staff)
            } else {
                lastError = "PIN errato"
            }
        } catch {
            lastError = "Verifica PIN fallita: \(error.displayMessage)"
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
        let session = session
        Task { try? await session.endShift() }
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
    static func preview(_ phase: Phase, error: String? = nil) -> AppModel {
        let m = AppModel(
            session: PreviewStationSession(),
            orderDelivery: .preview,
            data: .preview
        )
        m.phase = phase
        m.lastError = error
        return m
    }
}
#endif
