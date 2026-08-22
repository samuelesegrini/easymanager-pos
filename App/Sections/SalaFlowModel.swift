import Foundation
import Observation
import EMCore
import EMHardwareKit
import EMFiscalIT
import EMMoney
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
        /// I listini configurati, per il picker in cima alla presa comanda.
        let loadPriceLists: @Sendable () async throws -> [PriceList]
        /// I menù composti: gruppi di scelta e loro opzioni.
        let loadCombos: @Sendable () async throws -> ([ComboGroup], [ComboOption])
        /// I prezzi di un listino, per identificativo di piatto.
        let priceOverrides: @Sendable (UUID) async throws -> [UUID: Int]
        /// Il listino congelato su un ordine già aperto.
        let orderPriceList: @Sendable (UUID) async throws -> UUID?
        /// Il listino che il server applicherebbe **ora** in sala, per un tavolo
        /// non ancora aperto: la regola è sua, non se ne tiene una copia qui.
        let resolvePriceList: @Sendable () async throws -> UUID?
        /// Apre (o ritrova) l'ordine del tavolo: cambiare listino ha bisogno di
        /// un ordine su cui scrivere. È idempotente.
        let openOrder: @Sendable (UUID, Int, UUID?) async throws -> UUID
        /// Cambia il listino di un ordine aperto. Il server pretende il permesso.
        let setOrderPriceList: @Sendable (UUID, UUID?, UUID?) async throws -> Void

        /// I cinque parametri dei listini hanno un default inerte: chi costruisce
        /// le dipendenze per un test che non parla di prezzi non deve inventarsi
        /// cinque closure. Senza listini si vendono i prezzi di menù, che è
        /// esattamente ciò che l'app faceva prima della migrazione `00018`.
        init(
            loadMenu: @escaping @Sendable () async throws -> ([MenuCategory], [MenuItem]),
            loadDevices: @escaping @Sendable () async throws -> [DeviceRow],
            makeSubmissionService: @escaping @Sendable ([DeviceRow]) async -> OrderSubmissionService,
            now: @escaping @Sendable () -> Date,
            timeZone: @escaping @Sendable () -> TimeZone,
            loadPriceLists: @escaping @Sendable () async throws -> [PriceList] = { [] },
            loadCombos: @escaping @Sendable () async throws -> ([ComboGroup], [ComboOption]) = { ([], []) },
            priceOverrides: @escaping @Sendable (UUID) async throws -> [UUID: Int] = { _ in [:] },
            orderPriceList: @escaping @Sendable (UUID) async throws -> UUID? = { _ in nil },
            resolvePriceList: @escaping @Sendable () async throws -> UUID? = { nil },
            openOrder: @escaping @Sendable (UUID, Int, UUID?) async throws -> UUID = { _, _, _ in UUID() },
            setOrderPriceList: @escaping @Sendable (UUID, UUID?, UUID?) async throws -> Void = { _, _, _ in }
        ) {
            self.loadMenu = loadMenu
            self.loadDevices = loadDevices
            self.makeSubmissionService = makeSubmissionService
            self.now = now
            self.timeZone = timeZone
            self.loadPriceLists = loadPriceLists
            self.loadCombos = loadCombos
            self.priceOverrides = priceOverrides
            self.orderPriceList = orderPriceList
            self.resolvePriceList = resolvePriceList
            self.openOrder = openOrder
            self.setOrderPriceList = setOrderPriceList
        }

        static func live(
            menu: MenuRepository,
            devices: DeviceRepository,
            orders: OrderRepository,
            queue: PendingWriteQueue,
            buildRegistry: @escaping @Sendable ([DeviceRow]) async -> HardwareHub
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
                timeZone: { .current },
                loadPriceLists: { try await menu.priceLists() },
                loadCombos: {
                    async let gruppi = menu.comboGroups()
                    async let opzioni = menu.comboOptions()
                    return try await (gruppi, opzioni)
                },
                priceOverrides: { try await menu.priceOverrides(listId: $0) },
                orderPriceList: { try await orders.order(id: $0).priceListId },
                resolvePriceList: { try await menu.resolvePriceList(channel: .sala) },
                openOrder: { try await orders.openOrder(tableId: $0, covers: $1, waiterId: $2) },
                setOrderPriceList: {
                    try await orders.setPriceList(orderId: $0, priceListId: $1, staffId: $2)
                }
            )
        }
    }

    private(set) var categories: [MenuCategory] = []
    private(set) var items: [MenuItem] = []
    private(set) var devices: [DeviceRow] = []
    /// I listini fra cui la sala può scegliere.
    private(set) var priceLists: [PriceList] = []
    /// I gruppi di scelta dei menù composti, per tutto il menù.
    private(set) var comboGroups: [ComboGroup] = []
    /// Le opzioni di quei gruppi.
    private(set) var comboOptions: [ComboOption] = []
    /// Il listino in vigore sul tavolo che si sta servendo; `nil` = prezzi di menù.
    private(set) var currentPriceListId: UUID?
    /// Il menù con i prezzi del listino in vigore applicati.
    ///
    /// È quello che la presa comanda deve mostrare: se il tasto dicesse il
    /// prezzo di menù e il conto quello di listino, il cameriere annuncerebbe al
    /// cliente una cifra che poi non è quella da pagare.
    private(set) var pricedItems: [MenuItem] = []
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
            pricedItems = menu.1
            self.devices = devices
            lastError = nil
        } catch {
            lastError = "Dati sala non caricati: \(error.localizedDescription)"
        }
        // I listini non fanno fallire il caricamento della sala: senza di essi si
        // vende ai prezzi di menù, che è il comportamento di prima.
        priceLists = (try? await dependencies.loadPriceLists()) ?? []
        // Come i listini: un menù composto che non si carica non deve impedire
        // di prendere le comande normali.
        (comboGroups, comboOptions) = (try? await dependencies.loadCombos()) ?? ([], [])
    }

    /// Prepara la presa comanda di un tavolo: stabilisce quale listino vale e
    /// riprezza il menù di conseguenza.
    ///
    /// Un tavolo **già aperto** ha il suo listino congelato sull'ordine, e vale
    /// quello anche se nel frattempo è cambiata la fascia oraria — è la stessa
    /// regola del coperto. Un tavolo **libero** non ha ancora un ordine: si
    /// chiede al server quale listino applicherebbe adesso, perché è lui che lo
    /// deciderà fra un attimo in `open_order`.
    /// - Parameter table: Il tavolo che si sta per servire.
    func prepareTable(_ table: TableStatus) async {
        let listino: UUID?
        if let orderId = table.orderId {
            listino = try? await dependencies.orderPriceList(orderId)
        } else {
            listino = try? await dependencies.resolvePriceList()
        }
        await applyPriceList(listino)
    }

    /// Cambia a mano il listino del tavolo che si sta servendo.
    ///
    /// Ha bisogno di un ordine su cui scrivere: se il tavolo non è ancora
    /// aperto lo apre (`open_order` è idempotente), perché è quello che sta per
    /// succedere comunque. Il server rifiuta chi non ha il permesso
    /// `prezzo_libero`, e in quel caso a schermo resta il listino di prima.
    /// - Parameters:
    ///   - listId: Il nuovo listino, o `nil` per i prezzi di menù.
    ///   - table: Il tavolo servito.
    ///   - covers: I coperti da usare se il tavolo va aperto adesso.
    func changePriceList(_ listId: UUID?, table: TableStatus, covers: Int) async {
        do {
            let orderId: UUID
            if let existing = table.orderId {
                orderId = existing
            } else {
                orderId = try await dependencies.openOrder(
                    table.tableId, table.covers ?? max(1, covers), staff.id)
            }
            try await dependencies.setOrderPriceList(orderId, listId, staff.id)
            await applyPriceList(listId)
            lastError = nil
        } catch {
            lastError = "Listino non cambiato: \(error.localizedDescription)"
        }
    }

    private func applyPriceList(_ listId: UUID?) async {
        currentPriceListId = listId
        guard let listId else { pricedItems = items; return }
        let overrides = (try? await dependencies.priceOverrides(listId)) ?? [:]
        pricedItems = EMCore.applyPriceList(overrides, to: items)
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
