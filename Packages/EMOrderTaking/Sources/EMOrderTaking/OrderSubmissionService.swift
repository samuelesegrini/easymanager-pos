public import Foundation
public import EMDesignSystem
internal import EMCoreDomain
public import EMHardwareKit
internal import EMMoney
import os
#if canImport(MetricKit)
import MetricKit
#endif

/// Segnaposti per il Time Profiler: marcano gli intervalli dell'invio comanda
/// così in Instruments (Points of Interest) si vede se il tempo se ne va in rete
/// o in stampa, e si possono confrontare due run con Run Comparison.
private let signposter = OSSignposter(subsystem: "com.easymanager.ordertaking",
                                      category: .pointsOfInterest)

/// Log strutturato dell'invio comanda: cattura le uscite che altrimenti sono
/// mute (persistenza fallita, stampa fallita). Categoria "orders" filtrabile
/// nella console; tavolo/reparto/ordine in chiaro, niente nomi di persona.
private let logger = Logger(subsystem: "com.easymanager.ordertaking", category: "orders")

#if canImport(MetricKit)
/// Handle persistente di MetricKit: i signpost emessi qui vengono aggregati dal
/// sistema (tempo CPU, memoria, scritture logiche, durata) nella metrica
/// giornaliera `MXSignpostMetric`, così l'invio e la stampa hanno un costo misurato.
private let metricLog = MXMetricManager.makeLogHandle(category: "orders")
#endif

/// Gli errori che l'invio di una comanda può sollevare.
extension OrderSubmissionService {
    /// `true` se rispedire questa comanda identica darebbe di nuovo lo stesso no.
    ///
    /// Serve a decidere se tenere l'invio in sospeso o buttarlo via: la coda in
    /// sospeso protegge dalla rete che cade, non dagli errori che si ripetono.
    /// - Parameter error: L'errore tornato dall'invio.
    /// - Returns: `true` se il rifiuto è definitivo, `false` se vale ritentare.
    public static func isDefinitiveRejection(_ error: Error) -> Bool {
        guard let failure = error as? EMCoreError else { return false }
        return switch failure {
        case .forbidden, .validation, .notFound, .conflict:
            true
        case .configuration, .cancelled, .unauthenticated, .connectivity,
             .invalidResponse, .backend:
            false
        }
    }
}

public enum OrderSubmissionError: FallimentoLeggibile, Sendable, Equatable {
    /// Un invio per questa bozza è già in corso: attendere il suo esito.
    case inProgress
    /// Il server ha risposto senza righe autorevoli: non è possibile ricavare l'ordine.
    case emptyAuthoritativeResponse

    public var displayMessage: String {
        switch self {
        case .inProgress:
            String(localized: "Invio già in corso: attendi.", bundle: .module)
        case .emptyAuthoritativeResponse:
            String(localized: "Il server non ha restituito le righe della comanda.", bundle: .module)
        }
    }
}

/// Le dipendenze iniettabili dell'invio comanda: come si salva e come si stampa.
///
/// Separa consegna durevole e stampa. In produzione si costruisce con
/// ``live(delivery:registry:)``.
public struct OrderSubmissionDependencies: Sendable {
    let deliver: @Sendable (OrderSubmissionIntent) async throws -> DeliveryOutcome
    public let print: @Sendable (String, PrintDocument) async throws -> Void

    /// Creates dependencies from the feature-owned durable delivery seam.
    public init(
        delivery: any OrderDelivering,
        print: @escaping @Sendable (String, PrintDocument) async throws -> Void
    ) {
        deliver = { intent in try await delivery.deliver(intent) }
        self.print = print
    }

    /// Direct scripted adapter retained internally for deterministic service tests.
    init(
        submit: @escaping @Sendable (
            UUID, UUID, Int, UUID?, [NewOrderLine]
        ) async throws -> [OrderLine],
        print: @escaping @Sendable (String, PrintDocument) async throws -> Void
    ) {
        deliver = { intent in
            let lines = try await submit(
                intent.id,
                intent.tableID,
                intent.covers,
                intent.waiterID,
                intent.lines
            )
            guard let orderID = lines.first?.orderId else {
                throw OrderSubmissionError.emptyAuthoritativeResponse
            }
            return .delivered(OrderSubmissionReceipt(orderID: orderID, lines: lines))
        }
        self.print = print
    }

    /// Live durable delivery plus department printing.
    public static func live(delivery: any OrderDelivering,
                            registry: HardwareHub) -> Self {
        Self(
            delivery: delivery,
            print: { department, job in
                let printer = try await registry.printDevice(department: department)
                try await printer.print(job)
            }
        )
    }
}

/// Una comanda di reparto che non è riuscita a stampare.
///
/// La riga è comunque salvata a database: questo tipo conserva il documento e il
/// motivo per poter ristampare senza reinviare nulla al server.
public struct OrderPrintFailure: Sendable, Equatable {
    /// Il reparto la cui stampa è fallita.
    public let department: String
    /// Il messaggio d'errore da mostrare in sala.
    public let message: String
    /// La comanda che non è uscita. Tenuta qui per poterla ristampare: la
    /// riga è salvata a database ma senza carta la cucina non la vede.
    public let job: PrintDocument
}

/// L'esito di un invio comanda: l'ordine creato e le eventuali stampe fallite.
public struct OrderSubmissionOutcome: Sendable, Equatable {
    /// Confirmed, durably queued, or definitively rejected delivery state.
    public let delivery: DeliveryOutcome
    /// Le stampe di reparto non riuscite; vuoto se è andato tutto a buon fine.
    public let printFailures: [OrderPrintFailure]

    /// Available only after authoritative server confirmation.
    public var orderId: UUID? {
        switch delivery {
        case .delivered(let receipt), .deliveredPendingCleanup(let receipt, _):
            receipt.orderID
        case .queued, .rejected:
            nil
        }
    }
}

/// Il servizio che invia una comanda: salva le righe e stampa per reparto.
///
/// Orchestra l'operazione che il cameriere aspetta, dall'inizio alla fine:
/// apre la submission sulla ``OrderDraft``, salva via le dipendenze, costruisce
/// le comande per reparto con ``OrderPrintBuilder`` e le stampa. Se il salvataggio
/// riesce ma una stampa no, l'ordine resta valido e i reparti falliti tornano
/// nell'``OrderSubmissionOutcome`` per la ristampa.
public struct OrderSubmissionService: Sendable {
    private let dependencies: OrderSubmissionDependencies

    /// Crea il servizio con le sue dipendenze.
    /// - Parameter dependencies: Come salvare e come stampare (vedi ``OrderSubmissionDependencies/live(delivery:registry:)``).
    public init(dependencies: OrderSubmissionDependencies) {
        self.dependencies = dependencies
    }

    /// Invia la bozza di un tavolo: la salva e stampa le comande di reparto.
    ///
    /// Salva in modo idempotente (vedi `Orders.submitOrder` di `EMCore`);
    /// se il salvataggio fallisce, la submission viene annullata e l'errore
    /// rilanciato. Se invece riesce ma qualche stampa no, l'ordine è valido e i
    /// reparti falliti finiscono in ``OrderSubmissionOutcome/printFailures``.
    /// - Parameters:
    ///   - draft: La bozza da inviare.
    ///   - tableId: Il tavolo servito.
    ///   - tableName: Il nome del tavolo, stampato sulle comande.
    ///   - covers: Il numero di coperti.
    ///   - waiterId: Il cameriere che invia, se noto.
    ///   - waiterName: Il nome del cameriere, stampato sulle comande.
    ///   - time: L'orario da stampare sulle comande.
    /// - Returns: L'esito con l'ordine creato e le eventuali stampe fallite.
    /// - Throws: ``OrderSubmissionError`` o un errore di rete se il salvataggio non riesce.
    @MainActor
    public func send(draft: OrderDraft, tableId: UUID, tableName: String,
                     covers: Int, waiterId: UUID?, waiterName: String,
                     time: String, createdAt: Date = .now) async throws -> OrderSubmissionOutcome {
        // L'operazione che il cameriere aspetta: end-to-end, chiusa su ogni uscita.
        let sending = signposter.beginInterval("send order", id: signposter.makeSignpostID())
        defer { signposter.endInterval("send order", sending) }
        #if canImport(MetricKit)
        unsafe mxSignpost(.begin, log: metricLog, name: "send order")
        defer { unsafe mxSignpost(.end, log: metricLog, name: "send order") }
        #endif

        let batch = try draft.beginSubmission(tableId: tableId)
        let deliveryOutcome: DeliveryOutcome
        let persisting = signposter.beginInterval("persist order", id: signposter.makeSignpostID())
        do {
            deliveryOutcome = try await dependencies.deliver(OrderSubmissionIntent(
                id: batch.id,
                tableID: tableId,
                covers: covers,
                waiterID: waiterId,
                lines: batch.newLines,
                createdAt: createdAt
            ))
        } catch {
            signposter.endInterval("persist order", persisting)
            logger.error("invio comanda fallito tavolo=\(tableName, privacy: .public): \(String(describing: error), privacy: .public)")
            // Un rifiuto definitivo non si mette in coda: rispedirlo darebbe lo
            // stesso esito e il tavolo non riuscirebbe più a inviare nulla.
            if Self.isDefinitiveRejection(error) {
                draft.discardSubmission(batch)
            } else {
                draft.cancelSubmission(batch)
            }
            throw error
        }
        signposter.endInterval("persist order", persisting)

        switch deliveryOutcome {
        case .queued:
            draft.completeSubmission(batch)
            return OrderSubmissionOutcome(delivery: deliveryOutcome, printFailures: [])
        case .rejected:
            draft.discardSubmission(batch)
            return OrderSubmissionOutcome(delivery: deliveryOutcome, printFailures: [])
        case .delivered(let receipt), .deliveredPendingCleanup(let receipt, _):
            let jobs = OrderPrintBuilder.jobs(
                tableName: tableName,
                waiter: waiterName,
                time: time,
                lines: receipt.lines
            )
            draft.completeSubmission(batch)

            let ordered = jobs.keys.sorted().compactMap { department in
                jobs[department].map { (department, $0) }
            }
            let failures = await print(ordered)
            logger.notice("comanda inviata tavolo=\(tableName, privacy: .public) ordine=\(receipt.orderID.uuidString, privacy: .public) reparti=\(ordered.count) falliti=\(failures.count)")
            return OrderSubmissionOutcome(delivery: deliveryOutcome, printFailures: failures)
        }
    }

    /// Riprova solo le stampe fallite, senza reinviare la comanda.
    ///
    /// La comanda è già a database: qui si rifà uscire la carta e basta.
    /// - Parameter failures: Le stampe da ritentare (da ``OrderSubmissionOutcome/printFailures``).
    /// - Returns: Le stampe ancora fallite dopo il tentativo; vuoto se sono uscite tutte.
    public func reprint(_ failures: [OrderPrintFailure]) async -> [OrderPrintFailure] {
        await print(failures.map { ($0.department, $0.job) })
    }

    private func print(_ jobs: [(String, PrintDocument)]) async -> [OrderPrintFailure] {
        // Copre sia la stampa dell'invio sia la ristampa: la carta è I/O hardware,
        // spesso il pezzo più lento della comanda.
        let printing = signposter.beginInterval("print jobs", id: signposter.makeSignpostID())
        defer { signposter.endInterval("print jobs", printing) }
        #if canImport(MetricKit)
        unsafe mxSignpost(.begin, log: metricLog, name: "print jobs")
        defer { unsafe mxSignpost(.end, log: metricLog, name: "print jobs") }
        #endif
        var failures: [OrderPrintFailure] = []
        for (department, job) in jobs {
            do {
                try await dependencies.print(department, job)
            } catch let error as HardwareIssue {
                logger.error("stampa fallita reparto=\(department, privacy: .public): \(error.displayMessage, privacy: .public)")
                failures.append(.init(department: department,
                                      message: error.displayMessage, job: job))
            } catch {
                logger.error("stampa fallita reparto=\(department, privacy: .public): \(String(describing: error), privacy: .public)")
                failures.append(.init(department: department,
                                      message: error.localizedDescription, job: job))
            }
        }
        return failures
    }
}
