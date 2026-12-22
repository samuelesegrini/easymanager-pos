import Foundation
import Observation
import EMCore
import EMCoreDomain
import EMHardwareKit
import EMMoney
import EMOrderTaking
import EMOrderTakingHardware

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
    /// Costruisce il servizio d'invio al momento di inviare, con le stampanti
    /// attive in quel momento.
    ///
    /// Fino alla 0.1 i dispositivi arrivavano col catalogo del menù; ora il
    /// catalogo della presa comande non sa nulla di hardware, e le stampanti le
    /// legge chi compone il servizio.
    protocol SubmissionBuilding: Sendable {
        func makeService() async -> OrderSubmissionService
    }

    struct LiveSubmissionBuilder: SubmissionBuilding {
        let delivery: any OrderDelivering
        let activeDevices: @Sendable () async -> [DeviceConfiguration]
        let buildRegistry: @Sendable ([DeviceConfiguration]) async -> HardwareHub

        func makeService() async -> OrderSubmissionService {
            OrderSubmissionService(dependencies: OrderSubmissionDependencies(
                delivery: delivery,
                printer: StampantiAlBisogno(activeDevices: activeDevices, buildRegistry: buildRegistry)
            ))
        }
    }

    /// Le stampanti, lette alla prima stampa e non prima di inviare: senza rete
    /// chi prende l'ordine aspetterebbe un elenco che non gli serve, perché una
    /// comanda in coda non si stampa.
    private actor StampantiAlBisogno: OrderPrinting {
        private let activeDevices: @Sendable () async -> [DeviceConfiguration]
        private let buildRegistry: @Sendable ([DeviceConfiguration]) async -> HardwareHub
        private var lettura: Task<HardwareOrderPrinter, Never>?

        init(
            activeDevices: @escaping @Sendable () async -> [DeviceConfiguration],
            buildRegistry: @escaping @Sendable ([DeviceConfiguration]) async -> HardwareHub
        ) {
            self.activeDevices = activeDevices
            self.buildRegistry = buildRegistry
        }

        func print(_ ticket: OrderPrintTicket) async throws {
            // Una lettura sola anche se i reparti stampano insieme.
            let lettura = lettura ?? Task { [activeDevices, buildRegistry] in
                HardwareOrderPrinter(hub: await buildRegistry(await activeDevices()))
            }
            self.lettura = lettura
            try await lettura.value.print(ticket)
        }
    }

    /// Three feature-owned dependencies plus an explicit deterministic clock.
    /// The backend may be EMCore, SQLite, REST, or any adapter implementing the
    /// catalog and session contracts.
    struct Dependencies: Sendable {
        let catalog: any OrderCatalogData
        let session: any OrderSessionData
        let submission: any SubmissionBuilding
        let now: @Sendable () -> Date
        let timeZone: @Sendable () -> TimeZone

        init(
            catalog: any OrderCatalogData,
            session: any OrderSessionData,
            submission: any SubmissionBuilding,
            now: @escaping @Sendable () -> Date,
            timeZone: @escaping @Sendable () -> TimeZone
        ) {
            self.catalog = catalog
            self.session = session
            self.submission = submission
            self.now = now
            self.timeZone = timeZone
        }

        static func live(
            orderTaking: OrderTakingStores,
            delivery: any OrderDelivering,
            devices: any HardwareAdminData,
            buildRegistry: @escaping @Sendable ([DeviceConfiguration]) async -> HardwareHub
        ) -> Self {
            Self(
                catalog: orderTaking.catalog,
                session: orderTaking.session,
                submission: LiveSubmissionBuilder(
                    delivery: delivery,
                    // Una postazione che non legge i dispositivi invia lo
                    // stesso: la comanda conta più della carta.
                    activeDevices: { (try? await devices.active()) ?? [] },
                    buildRegistry: buildRegistry
                ),
                now: Date.init,
                timeZone: { .current }
            )
        }
    }

    private(set) var categories: [EMOrderTaking.MenuCategory] = []
    private(set) var items: [EMOrderTaking.MenuItem] = []
    /// I listini fra cui la sala può scegliere.
    private(set) var priceLists: [EMOrderTaking.PriceList] = []
    /// I gruppi di scelta dei menù composti, per tutto il menù.
    private(set) var comboGroups: [EMOrderTaking.ComboGroup] = []
    /// Le opzioni di quei gruppi.
    private(set) var comboOptions: [EMOrderTaking.ComboOption] = []
    /// Il listino in vigore sul tavolo che si sta servendo; `nil` = prezzi di menù.
    private(set) var currentPriceListId: UUID?
    /// Il canale dell'ordine che si sta battendo: al banco può essere asporto.
    private(set) var channel: EMOrderTaking.OrderChannel = .sala
    /// Il menù con i prezzi del listino in vigore applicati.
    ///
    /// È quello che la presa comanda deve mostrare: se il tasto dicesse il
    /// prezzo di menù e il conto quello di listino, il cameriere annuncerebbe al
    /// cliente una cifra che poi non è quella da pagare.
    private(set) var pricedItems: [EMOrderTaking.MenuItem] = []
    private(set) var sending = false
    private(set) var lastPrintFailures: [OrderPrintFailure] = []
    private(set) var lastDelivery: DeliveryOutcome?
    private var reprintService: OrderSubmissionService?
    var lastError: String?
    var lastMessage: String?

    let staff: Staff
    private let dependencies: Dependencies

    init(staff: Staff, dependencies: Dependencies) {
        self.staff = staff
        self.dependencies = dependencies
    }

    /// Carica il menù; in caso di errore aggiorna ``lastError``.
    func load() async {
        do {
            let snapshot = try await dependencies.catalog.snapshot()
            categories = snapshot.categories
            items = snapshot.items
            pricedItems = snapshot.items
            priceLists = snapshot.priceLists
            comboGroups = snapshot.comboGroups
            comboOptions = snapshot.comboOptions
            lastError = nil
        } catch {
            lastError = "Dati sala non caricati: \(error.displayMessage)"
        }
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
    func prepareTable(_ table: TavoloServito) async {
        let listino: UUID?
        if let orderId = table.orderId {
            listino = try? await dependencies.session.orderPriceList(orderID: orderId)
        } else {
            listino = try? await dependencies.session.resolvePriceList(channel: .sala)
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
    func changePriceList(_ listId: UUID?, table: TavoloServito, covers: Int) async {
        do {
            let orderId: UUID
            if let existing = table.orderId {
                orderId = existing
            } else {
                orderId = try await dependencies.session.openOrder(
                    tableID: table.tableId,
                    covers: table.covers ?? max(1, covers),
                    waiterID: staff.id
                )
            }
            try await dependencies.session.setOrderPriceList(
                orderID: orderId,
                priceListID: listId,
                staffID: staff.id
            )
            await applyPriceList(listId)
            lastError = nil
        } catch {
            lastError = "Listino non cambiato: \(error.displayMessage)"
        }
    }

    /// Passa l'ordine del banco ad asporto, o lo riporta al banco.
    ///
    /// Il canale decide due cose che il cliente paga: il listino (quello
    /// dell'asporto, se c'è) e il coperto, che per chi porta via non si conta.
    /// Va scelto prima di battere: il server rifiuta il cambio su un ordine
    /// che ha già righe, perché le righe hanno già il prezzo del canale di
    /// prima. Come per il listino, l'ordine si apre adesso se non c'è.
    /// - Parameters:
    ///   - nuovo: Il canale scelto.
    ///   - table: Lo slot del banco.
    func changeChannel(_ nuovo: EMOrderTaking.OrderChannel, table: TavoloServito) async {
        guard nuovo != channel else { return }
        do {
            let orderId: UUID
            if let existing = table.orderId {
                orderId = existing
            } else {
                orderId = try await dependencies.session.openOrder(
                    tableID: table.tableId, covers: 1, waiterID: staff.id)
            }
            let listino = try await dependencies.session.setOrderChannel(orderID: orderId, channel: nuovo)
            channel = nuovo
            await applyPriceList(listino)
            lastError = nil
        } catch {
            lastError = "Canale non cambiato: \(error.displayMessage)"
        }
    }

    private func applyPriceList(_ listId: UUID?) async {
        currentPriceListId = listId
        guard let listId else { pricedItems = items; return }
        let overrides = (try? await dependencies.catalog.priceOverrides(listID: listId)) ?? [:]
        pricedItems = EMOrderTaking.applyPriceList(overrides, to: items)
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
    func send(draft: OrderDraft, table: TavoloServito, covers: Int) async -> Bool {
        guard !sending, !draft.isEmpty else { return false }
        sending = true
        lastError = nil
        lastMessage = nil
        lastPrintFailures = []
        lastDelivery = nil
        defer { sending = false }

        let service = await dependencies.submission.makeService()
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
            lastDelivery = outcome.delivery
            switch outcome.delivery {
            case .queued:
                lastMessage = hasRemainingDraft
                    ? "Comanda salvata in attesa della rete. Restano righe da inviare."
                    : "Comanda salvata in attesa della rete."
            case .rejected(let rejection):
                lastError = "Comanda rifiutata (\(rejection.code)). Correggi la riga e reinvia."
                return false
            case .delivered where outcome.printFailures.isEmpty:
                lastMessage = hasRemainingDraft
                    ? "Comanda salvata. Restano righe da inviare."
                    : "Comanda inviata."
            case .deliveredPendingCleanup where outcome.printFailures.isEmpty:
                lastMessage = hasRemainingDraft
                    ? "Comanda inviata; pulizia locale in attesa. Restano righe da inviare."
                    : "Comanda inviata; pulizia locale in attesa."
            case .deliveredPendingCleanup, .delivered:
                lastPrintFailures = outcome.printFailures
                // Il dettaglio del driver resta nei log: al cameriere serve
                // sapere quale reparto non ha la comanda, non perché.
                lastError = "Comanda salvata, ma stampa fallita — "
                    + outcome.printFailures.map(\.department).joined(separator: ", ")
                    + (hasRemainingDraft ? ". Restano righe da inviare." : "")
            }
            // Una portata che nessuno chiama non esce mai: si dice subito, a chi
            // l'ha appena mandata.
            switch outcome.delivery {
            case .delivered(let receipt), .deliveredPendingCleanup(let receipt, _):
                if receipt.lines.contains(where: \.isHeld), let messaggio = lastMessage {
                    lastMessage = messaggio + " Le portate successive aspettano la tua chiamata."
                }
            case .queued, .rejected:
                break
            }
            return true
        } catch let error as OrderSubmissionError where error == .inProgress {
            lastError = "Invio già in corso: attendi."
            return false
        } catch where OrderSubmissionService.isDefinitiveRejection(error) {
            // Il server ha rifiutato prima di scrivere: non c'è niente di
            // salvato e reinviare darebbe lo stesso no. Consigliarlo, come si
            // faceva prima, mandava il cameriere a sbattere all'infinito.
            lastError = "Comanda rifiutata: \(error.messaggioPerOperatore) "
                + "Correggi la riga e reinvia — non è stato salvato niente."
            return false
        } catch {
            // Una richiesta fallita non dice se il server ha salvato o no: dirlo
            // "NON inviata" spinge la sala a riscrivere la comanda e a mandarla
            // due volte. Il reinvio dallo stesso tavolo riusa la submission.
            lastError = "Esito incerto: \(error.messaggioPerOperatore) "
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
                + stillFailing.map(\.department).joined(separator: ", ")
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
