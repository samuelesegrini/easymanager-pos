import Foundation
import MetricKit
import StateReporting
import Supabase
import OSLog

/// Le stati grossolani a cui attribuire le prestazioni (hang, CPU, dischi…).
///
/// Volutamente pochi e fissi: gli strumenti diagnostici aggregano per etichetta
/// univoca, quindi valori dinamici frammenterebbero i dati in secchielli inutili.
enum AppState: String, Sendable {
    case loading, setup, locked, ready
}

/// La schermata/flusso attivo, su un dominio separato da ``AppState``: così un
/// hang si attribuisce al lavoro in corso ("in comanda") e non solo alla fase.
enum Screen: String, Sendable {
    case home, sala, ordertaking, hardwareAdmin

    var label: String {
        switch self {
        case .home: "Home"
        case .sala: "Sala"
        case .ordertaking: "EMOrderTaking"
        case .hardwareAdmin: "HardwareAdmin"
        }
    }
}

/// Punto d'ingresso unico dell'osservabilità MetricKit + StateReporting dell'app.
///
/// MetricKit *segnala* gli hang (con lo stack), non li cancella: questi report
/// dicono *dove* guardare. Usa ``MetricManager`` che attribuisce le metriche allo
/// stato attivo (``AppState`` e ``Screen``) tramite StateReporting.
enum Metrics {
    /// Avvia la ricezione dei report. Da chiamare una volta all'avvio.
    static func start() { StateMetrics.shared.start() }

    /// Comunica la fase dell'app perché hang e metriche vi si attacchino.
    static func report(_ state: AppState) { StateMetrics.shared.report(state) }

    /// Comunica la schermata/flusso attivo (dominio separato dalla fase).
    static func report(_ screen: Screen) { StateMetrics.shared.report(screen) }

    /// Inietta il client Supabase autenticato per l'upload dei report.
    static func setClient(_ client: SupabaseClient) { StateMetrics.shared.setClient(client) }

    /// Misura un compito d'avvio: il tempo finisce nel `MetricReport` giornaliero.
    @MainActor static func trackLaunch(id: String, _ operation: () async -> Void) async {
        await StateMetrics.shared.trackLaunch(id: id, operation)
    }
}

/// Salva su disco il JSON grezzo di un report, per ispezione o upload successivo.
///
/// Finisce in `Documents/Metrics/`. Per vederlo nell'app File aggiungere
/// `UIFileSharingEnabled` e `LSSupportsOpeningDocumentsInPlace` all'Info.plist.
enum MetricsStore {
    static func save(_ json: Data, kind: String) {
        let dir = URL.documentsDirectory.appending(path: "Metrics")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? json.write(to: dir.appending(path: "\(kind)-\(UUID().uuidString).json"))
    }
}

/// Riga inserita in `metric_reports`: il report va in `payload` come `jsonb`.
private struct MetricRow<Payload: Encodable>: Encodable {
    let device_id: String
    let kind: String
    let payload: Payload
}

/// Osservabilità: `MetricManager` con attribuzione per stato.
///
/// Riceve i report via le sequenze async, li serializza raggruppati per dominio
/// (`byStateReportingDomain`) — così un hang si legge come "bloccato in stampa" —
/// e ne carica una copia su Supabase (tabella `metric_reports`).
final class StateMetrics: @unchecked Sendable {
    static let shared = StateMetrics()
    static let stateDomain: StateReportingDomain = "com.easymanager.app.state"
    static let screenDomain: StateReportingDomain = "com.easymanager.app.screen"

    /// Id d'installazione stabile per distinguere i dispositivi nel backend, senza
    /// toccare `UIDevice`/MainActor: un UUID persistito in `UserDefaults`.
    static let deviceID: String = {
        let key = "metrics.deviceID"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: key)
        return fresh
    }()

    private let manager = MetricManager(
        enabledStateReportingDomains: [StateMetrics.stateDomain, StateMetrics.screenDomain]
    )
    // ponytail: niente metadato — l'etichetta di stato basta. `StateReporter` default
    // i tipi generici a `Never`, quindi i reporter sono `StateReporter<Never, Never>`.
    private let stateReporter = StateReporter.reporter(for: StateMetrics.stateDomain.rawValue)
    private let screenReporter = StateReporter.reporter(for: StateMetrics.screenDomain.rawValue)
    private let log = Logger(subsystem: "com.easymanager.app", category: "metrics")
    private var tasks: [Task<Void, Never>] = []
    // ponytail: settato una volta all'avvio (main), letto nei gestori report (raro,
    // giornaliero) — nessuna sovrapposizione reale, quindi niente lock per un
    // riferimento di fatto immutabile dopo il primo set.
    nonisolated(unsafe) private var client: SupabaseClient?

    /// Ascolta metriche e diagnostica finché il processo vive.
    func start() {
        tasks.append(Task { [weak self] in
            guard let self else { return }
            for await report in manager.metricReports { await save(metric: report) }
        })
        tasks.append(Task { [weak self] in
            guard let self else { return }
            for await report in manager.diagnosticReports { await handle(diagnostic: report) }
        })
    }

    /// Segnala una transizione di fase (registrata solo se l'etichetta cambia).
    func report(_ state: AppState) {
        stateReporter.reportTransition(to: state.rawValue.capitalized)
    }

    /// Segnala una transizione di schermata (dominio separato dalla fase).
    func report(_ screen: Screen) {
        screenReporter.reportTransition(to: screen.label)
    }

    func setClient(_ client: SupabaseClient) { self.client = client }

    @MainActor func trackLaunch(id: String, _ operation: () async -> Void) async {
        await manager.trackLaunchTask(id: LaunchTaskID(stringLiteral: id)) {
            await operation()
        }
    }

    private func save(metric report: MetricReport) async {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.userInfo[MetricReport.encodingFormatKey] = MetricReport.EncodingFormat.byStateReportingDomain
        if let data = try? encoder.encode(report) { MetricsStore.save(data, kind: "metric") }
        await upload(report, kind: "metric")
    }

    private func handle(diagnostic report: DiagnosticReport) async {
        // Contesto allo scatto dell'evento: lo stato attivo e — cruciale — i
        // signpost aperti in quel momento. Un hang mentre "print jobs" è attivo
        // punta il dito sul percorso di stampa Epson, non solo sullo stack.
        let env = report.environment
        let signposts = env.signpostData.map(\.name).joined(separator: ", ")
        let ctx = "stati=\(String(describing: env.states)) signpost=[\(signposts)]"
        switch report.result {
        case let .hang(d):
            log.error("HANG \(d.hangDuration.description, privacy: .public) \(ctx, privacy: .public)")
        case let .crash(d):
            log.fault("CRASH \(String(describing: d.terminationReason), privacy: .public) \(ctx, privacy: .public)")
        case let .cpuException(d):
            log.error("CPU \(d.totalCPUTime.description, privacy: .public) su \(d.totalSampledTime.description, privacy: .public) \(ctx, privacy: .public)")
        case let .diskWriteException(d):
            log.error("SCRITTURE \(d.totalBytesWritten.description, privacy: .public) \(ctx, privacy: .public)")
        case let .appLaunch(d):
            log.error("AVVIO LENTO \(d.launchDuration.description, privacy: .public) \(ctx, privacy: .public)")
        case .memoryException:
            log.error("MEMORIA: terminato per limite \(ctx, privacy: .public)")
        @unknown default:
            break
        }
        if let data = try? JSONEncoder().encode(report) { MetricsStore.save(data, kind: "diagnostic") }
        await upload(report, kind: "diagnostic")
    }

    /// Inserisce il report (come `jsonb`) su Supabase; best-effort, la copia
    /// locale resta il fallback se la rete non c'è.
    private func upload<R: Encodable & Sendable>(_ report: R, kind: String) async {
        guard let client else { return }
        do {
            try await client.from("metric_reports")
                .insert(MetricRow(device_id: Self.deviceID, kind: kind, payload: report))
                .execute()
        } catch {
            log.error("upload metriche fallito: \(String(describing: error), privacy: .public)")
        }
    }
}
