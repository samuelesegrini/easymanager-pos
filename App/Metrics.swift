import Foundation
import MetricKit
import StateReporting
import OSLog

/// Le stati grossolani a cui attribuire le prestazioni (hang, CPU, dischi…).
///
/// Volutamente pochi e fissi: gli strumenti diagnostici aggregano per etichetta
/// univoca, quindi valori dinamici frammenterebbero i dati in secchielli inutili.
enum AppState: String, Sendable {
    case loading, setup, locked, ready
}

/// Punto d'ingresso unico dell'osservabilità MetricKit + StateReporting dell'app.
///
/// MetricKit *segnala* gli hang (con lo stack), non li cancella: questi report
/// dicono *dove* guardare. Usa ``MetricManager`` (iOS 27) che attribuisce le
/// metriche allo ``AppState`` attivo tramite StateReporting.
enum Metrics {
    /// Avvia la ricezione dei report. Da chiamare una volta all'avvio.
    static func start() { StateMetrics.shared.start() }

    /// Comunica lo stato corrente dell'app perché hang e metriche vi si attacchino.
    static func report(_ state: AppState) { StateMetrics.shared.report(state) }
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

/// Osservabilità: `MetricManager` con attribuzione per stato.
///
/// Riceve i report via le sequenze async e li serializza raggruppati per dominio
/// (`byStateReportingDomain`), così un hang si legge come "bloccato in stampa".
final class StateMetrics: @unchecked Sendable {
    static let shared = StateMetrics()
    static let domain: StateReportingDomain = "com.easymanager.app.state"

    private let manager = MetricManager(enabledStateReportingDomains: [StateMetrics.domain])
    // ponytail: niente metadato — l'etichetta di stato basta. `StateReporter` default
    // i tipi generici a `Never`, quindi `reporter` è `StateReporter<Never, Never>`.
    private let reporter = StateReporter.reporter(for: StateMetrics.domain.rawValue)
    private let log = Logger(subsystem: "com.easymanager.app", category: "metrics")
    private var tasks: [Task<Void, Never>] = []

    /// Ascolta metriche e diagnostica finché il processo vive.
    func start() {
        tasks.append(Task { [weak self] in
            guard let self else { return }
            for await report in manager.metricReports { save(metric: report) }
        })
        tasks.append(Task { [weak self] in
            guard let self else { return }
            for await report in manager.diagnosticReports { handle(diagnostic: report) }
        })
    }

    /// Segnala una transizione di stato (registrata solo se l'etichetta cambia).
    func report(_ state: AppState) {
        reporter.reportTransition(to: state.rawValue.capitalized)
    }

    private func save(metric report: MetricReport) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.userInfo[MetricReport.encodingFormatKey] = MetricReport.EncodingFormat.byStateReportingDomain
        if let data = try? encoder.encode(report) { MetricsStore.save(data, kind: "metric") }
    }

    private func handle(diagnostic report: DiagnosticReport) {
        switch report.result {
        case let .hang(diagnostic):
            log.error("HANG \(diagnostic.hangDuration.description, privacy: .public) stati=\(String(describing: report.environment.states), privacy: .public)")
        case let .crash(diagnostic):
            log.fault("CRASH \(String(describing: diagnostic.terminationReason), privacy: .public)")
        default:
            break
        }
        if let data = try? JSONEncoder().encode(report) { MetricsStore.save(data, kind: "diagnostic") }
    }
}
