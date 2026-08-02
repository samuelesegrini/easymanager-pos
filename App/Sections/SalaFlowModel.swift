import Foundation
import Observation
import EMCore
import EMHardwareKit
import EMOrderTaking

/// Lo stato osservabile del flusso di sala: menù, dispositivi e invio comande.
///
/// Fa da ponte tra la UI di sala e le feature: carica menù e dispositivi,
/// costruisce al volo il servizio d'invio (`OrderSubmissionService` di
/// `OrderTaking`) e ne traduce l'esito in messaggi per il cameriere — compreso
/// il caso spinoso dell'esito incerto, dove invita a reinviare dallo stesso
/// tavolo perché l'invio è idempotente e non crea doppioni. Le dipendenze sono
/// iniettabili via ``Dependencies`` per i test.
@Observable
@MainActor
final class SalaFlowModel {
    /// Le dipendenze iniettabili del flusso di sala: come caricare i dati,
    /// costruire il servizio d'invio e leggere l'orario.
    struct Dependencies: Sendable {
        let loadMenu: @Sendable () async throws -> ([MenuCategory], [MenuItem])
        let loadDevices: @Sendable () async throws -> [DeviceRow]
        let makeSubmissionService: @Sendable ([DeviceRow]) async -> OrderSubmissionService
        let now: @Sendable () -> Date
        let timeZone: @Sendable () -> TimeZone

        init(
            loadMenu: @escaping @Sendable () async throws -> ([MenuCategory], [MenuItem]),
            loadDevices: @escaping @Sendable () async throws -> [DeviceRow],
            makeSubmissionService: @escaping @Sendable ([DeviceRow]) async -> OrderSubmissionService,
            now: @escaping @Sendable () -> Date,
            timeZone: @escaping @Sendable () -> TimeZone
        ) {
            self.loadMenu = loadMenu
            self.loadDevices = loadDevices
            self.makeSubmissionService = makeSubmissionService
            self.now = now
            self.timeZone = timeZone
        }

        static func live(
            menu: MenuRepository,
            devices: DeviceRepository,
            orders: OrderRepository,
            queue: PendingWriteQueue,
            buildRegistry: @escaping @Sendable ([DeviceRow]) async -> HardwareRegistry
        ) -> Self {
            Self(
                loadMenu: {
                    async let categories = menu.categories()
                    async let items = menu.items()
                    return try await (categories, items)
                },
                loadDevices: { try await devices.devices() },
                makeSubmissionService: { rows in
                    let registry = await buildRegistry(rows)
                    let base = OrderSubmissionDependencies.live(orders: orders, registry: registry)
                    // Si avvolge la sola scrittura: se cade la rete la comanda va in
                    // coda invece di perdersi. La stampa resta com'era — rigiocarla
                    // produrrebbe comande di carta doppie.
                    return OrderSubmissionService(dependencies: OrderSubmissionDependencies(
                        submit: { submissionId, tableId, covers, waiterId, lines in
                            do {
                                return try await base.submit(submissionId, tableId, covers, waiterId, lines)
                            } catch {
                                if OfflineOrderQueue.isConnectivity(error),
                                   let payload = try? JSONEncoder().encode(PendingOrderPayload(
                                       submissionId: submissionId, tableId: tableId, covers: covers,
                                       waiterId: waiterId, lines: lines)) {
                                    await queue.enqueue(PendingWrite(id: submissionId,
                                                                     kind: "submit_order",
                                                                     payload: payload,
                                                                     createdAt: Date()))
                                }
                                throw error
                            }
                        },
                        print: base.print
                    ))
                },
                now: Date.init,
                timeZone: { .current }
            )
        }
    }

    private(set) var categories: [MenuCategory] = []
    private(set) var items: [MenuItem] = []
    private(set) var devices: [DeviceRow] = []
    private(set) var sending = false
    private(set) var lastPrintFailures: [OrderPrintFailure] = []
    private var reprintService: OrderSubmissionService?
    var lastError: String?
    var lastMessage: String?

    let staff: Staff
    private let dependencies: Dependencies

    init(staff: Staff, dependencies: Dependencies) {
        self.staff = staff
        self.dependencies = dependencies
    }

    /// Carica menù e dispositivi in parallelo; in caso di errore aggiorna ``lastError``.
    func load() async {
        do {
            async let loadedMenu = dependencies.loadMenu()
            async let loadedDevices = dependencies.loadDevices()
            let (menu, devices) = try await (loadedMenu, loadedDevices)
            categories = menu.0
            items = menu.1
            self.devices = devices
            lastError = nil
        } catch {
            lastError = "Dati sala non caricati: \(error.localizedDescription)"
        }
    }

    /// Invia la bozza per un tavolo e traduce l'esito in messaggi per la sala.
    ///
    /// Ignora l'invito se un invio è già in corso o la bozza è vuota. Su stampa
    /// fallita conserva i reparti mancati per la ristampa; su esito incerto
    /// invita a reinviare dallo stesso tavolo, dove l'idempotenza evita i doppioni.
    /// - Parameters:
    ///   - draft: La bozza da inviare.
    ///   - table: Il tavolo servito.
    ///   - covers: Le persone sedute. Va chiesto, non dedotto dai posti del
    ///     tavolo: da quando c'è il coperto è denaro, e due persone a un tavolo
    ///     da sei pagherebbero sei coperti. `open_order` lo congela al primo
    ///     invio, quindi sui successivi vale quello già registrato sull'ordine.
    /// - Returns: `true` se l'invio è stato tentato e la comanda risulta salvata.
    @discardableResult
    func send(draft: OrderDraft, table: TableStatus, covers: Int) async -> Bool {
        guard !sending, !draft.isEmpty else { return false }
        sending = true
        lastError = nil
        lastMessage = nil
        lastPrintFailures = []
        defer { sending = false }

        let service = await dependencies.makeSubmissionService(devices)
        reprintService = service
        do {
            let outcome = try await service.send(
                draft: draft,
                tableId: table.tableId,
                tableName: table.name,
                covers: table.covers ?? max(1, covers),
                waiterId: staff.id,
                waiterName: staff.name,
                time: Self.hhmm(dependencies.now(), timeZone: dependencies.timeZone())
            )
            let hasRemainingDraft = !draft.isEmpty
            if outcome.printFailures.isEmpty {
                lastMessage = hasRemainingDraft
                    ? "Comanda salvata. Restano righe da inviare."
                    : "Comanda inviata."
            } else {
                lastPrintFailures = outcome.printFailures
                lastError = "Comanda salvata, ma stampa fallita — "
                    + outcome.printFailures
                        .map { "\($0.department): \($0.message)" }
                        .joined(separator: "; ")
                    + (hasRemainingDraft ? ". Restano righe da inviare." : "")
            }
            return true
        } catch let error as OrderSubmissionError where error == .inProgress {
            lastError = "Invio già in corso: attendi."
            return false
        } catch where OrderSubmissionService.isDefinitiveRejection(error) {
            // Il server ha rifiutato prima di scrivere: non c'è niente di
            // salvato e reinviare darebbe lo stesso no. Consigliarlo, come si
            // faceva prima, mandava il cameriere a sbattere all'infinito.
            lastError = "Comanda rifiutata: \(error.localizedDescription). "
                + "Correggi la riga e reinvia — non è stato salvato niente."
            return false
        } catch {
            // Una richiesta fallita non dice se il server ha salvato o no: dirlo
            // "NON inviata" spinge la sala a riscrivere la comanda e a mandarla
            // due volte. Il reinvio dallo stesso tavolo riusa la submission.
            lastError = "Esito incerto: \(error.localizedDescription). "
                + "Reinvia dallo stesso tavolo — non crea doppioni."
            return false
        }
    }

    /// Ristampa le sole comande di reparto rimaste senza carta.
    func reprintFailedTickets() async {
        guard let service = reprintService, !lastPrintFailures.isEmpty else { return }
        sending = true
        defer { sending = false }

        let stillFailing = await service.reprint(lastPrintFailures)
        lastPrintFailures = stillFailing
        if stillFailing.isEmpty {
            lastError = nil
            lastMessage = "Comanda ristampata."
        } else {
            lastError = "Ristampa fallita — "
                + stillFailing.map { "\($0.department): \($0.message)" }
                    .joined(separator: "; ")
        }
    }

    nonisolated static func hhmm(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
