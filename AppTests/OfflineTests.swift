import Foundation
import Synchronization
import Testing
import EMCoreDomain
import EMFloorPlan
import EMOrderTaking
@testable import EasyManager

private final class MemoriaCache: LocalCache, SecretStore {
    private let voci = Mutex<[String: Data]>([:])
    func data(for key: String) -> Data? { voci.withLock { $0[key] } }
    func store(_ data: Data, for key: String) { voci.withLock { $0[key] = data } }
    func load() -> Data? { data(for: "segreto") }
    func save(_ data: Data) { store(data, for: "segreto") }
}

private final class Orologio: Sendable {
    let adesso = Mutex(Date(timeIntervalSince1970: 1_000_000))
    func avanza(_ secondi: TimeInterval) { adesso.withLock { $0 += secondi } }
}

/// Una sessione che va e viene come la rete.
private final class SessioneRete: AppSession {
    struct Stato { var guasto: AdminDataFailure?; var pin = "1234"; var verifiche = 0 }
    let stato: Mutex<Stato>
    init(guasto: AdminDataFailure? = nil) { stato = Mutex(Stato(guasto: guasto)) }

    func imposta(_ guasto: AdminDataFailure?) { stato.withLock { $0.guasto = guasto } }
    private func controlla() throws(AdminDataFailure) {
        if let guasto = stato.withLock({ $0.guasto }) { throw guasto }
    }
    func restore() async throws(AdminDataFailure) -> Station {
        try controlla()
        return .previewSala
    }
    func configure(_ credentials: StationCredentials) async throws(AdminDataFailure) -> Station {
        try controlla()
        return .previewSala
    }
    func verifyPIN(staffID: UUID, pin: String) async throws(AdminDataFailure) -> Bool {
        try controlla()
        return stato.withLock { $0.verifiche += 1; return $0.pin == pin }
    }
    func endShift() async throws(AdminDataFailure) { try controlla() }
    func minimumAppVersion() async throws(AdminDataFailure) -> AppVersion {
        try controlla()
        return AppVersion(major: 0, minor: 7, patch: 0)
    }
    func updateFeedback(
        soundEnabled: Bool, hapticsEnabled: Bool, volume: Int
    ) async throws(AdminDataFailure) {}
}

private actor TrasportoRete: OrderSubmissionTransport {
    let esito: Result<OrderSubmissionReceipt, OrderTransportFailure>
    init(_ esito: Result<OrderSubmissionReceipt, OrderTransportFailure>) { self.esito = esito }
    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt { try esito.get() }
}

@MainActor
@Suite("Senza rete")
struct OfflineTests {
    private let cache = MemoriaCache()
    private let orologio = Orologio()
    private let anna = Staff.previewMario

    private func accesso() -> OfflineAccess {
        OfflineAccess(cache: cache, secrets: cache, fingerprint: { $0 + $1 },
                      now: { [orologio] in orologio.adesso.withLock { $0 } })
    }

    private func modello(
        _ sessione: SessioneRete,
        trasporto: Result<OrderSubmissionReceipt, OrderTransportFailure>
            = .failure(.unavailable(outcomeMayHaveCommitted: false)),
        coda: PreviewOrderOutbox = PreviewOrderOutbox(),
        carta: CartaReparto? = nil
    ) -> AppModel {
        AppModel(
            session: sessione,
            orderDelivery: OrderDelivery(outbox: coda, transport: TrasportoRete(trasporto)),
            data: .preview, offline: accesso(), carta: carta
        )
    }

    // MARK: Il PIN

    @Test("Senza rete vale solo un PIN già accettato qui")
    func onlyAPINTheServerAcceptedHereWorks() {
        let accesso = accesso()
        #expect(accesso.verify(pin: "1234", staffID: anna.id) == .needsNetwork)
        accesso.accept(pin: "1234", staffID: anna.id)
        #expect(accesso.verify(pin: "1234", staffID: anna.id) == .accepted)
        #expect(accesso.verify(pin: "9999", staffID: anna.id) == .wrongPIN)
        #expect(accesso.verify(pin: "1234", staffID: UUID()) == .needsNetwork)
    }

    @Test("Dopo sedici ore serve di nuovo il server")
    func theRememberedPINExpires() {
        let accesso = accesso()
        accesso.accept(pin: "1234", staffID: anna.id)
        orologio.avanza(OfflineAccess.validity - 1)
        #expect(accesso.verify(pin: "1234", staffID: anna.id) == .accepted)
        orologio.avanza(1)
        #expect(accesso.verify(pin: "1234", staffID: anna.id) == .needsNetwork)
    }

    @Test("Spostare indietro l'orologio non allunga la validità")
    func aClockSetBackIsNotTrusted() {
        let accesso = accesso()
        accesso.accept(pin: "1234", staffID: anna.id)
        orologio.avanza(-60)
        #expect(accesso.verify(pin: "1234", staffID: anna.id) == .needsNetwork)
    }

    @Test("Cinque errori chiudono l'ingresso senza rete, anche riavviando")
    func repeatedFailuresLockOfflineAccess() {
        accesso().accept(pin: "1234", staffID: anna.id)
        for _ in 0..<OfflineAccess.maximumFailures {
            #expect(accesso().verify(pin: "0000", staffID: anna.id) == .wrongPIN)
        }
        #expect(accesso().verify(pin: "1234", staffID: anna.id) == .needsNetwork)
    }

    @Test("Un'altra postazione non eredita i PIN di quella di prima")
    func aNewStationForgetsThePINs() {
        let accesso = accesso()
        accesso.remember(.previewSala)
        accesso.accept(pin: "1234", staffID: anna.id)
        accesso.remember(.previewSala)
        #expect(accesso.verify(pin: "1234", staffID: anna.id) == .accepted)
        accesso.remember(.previewCassa)
        #expect(accesso.verify(pin: "1234", staffID: anna.id) == .needsNetwork)
    }

    // MARK: L'avvio e il ritorno della rete

    @Test("Senza rete si riapre la postazione ricordata; una sessione scaduta no")
    func startupUsesTheRememberedStation() async {
        accesso().remember(.previewSala)

        let senzaRete = modello(SessioneRete(guasto: .unavailable(nil)))
        await senzaRete.start()
        #expect(senzaRete.phase == .locked(.previewSala))
        #expect(senzaRete.isOffline)

        let scaduta = modello(SessioneRete(guasto: .unauthenticated))
        await scaduta.start()
        #expect(scaduta.phase == .needsSetup)
    }

    @Test("Si entra senza rete, e al ritorno il turno si apre sul server")
    func reconnectingOpensTheShift() async {
        let sessione = SessioneRete()
        let model = modello(sessione)
        await model.start()
        await model.unlock(staff: anna, pin: "1234")
        model.lock()

        sessione.imposta(.unavailable(nil))
        await model.unlock(staff: anna, pin: "1234")
        #expect(model.phase == .ready(.previewSala, anna))
        #expect(model.isOffline)
        await model.reconnect()
        #expect(model.isOffline)

        sessione.imposta(nil)
        await model.reconnect()
        #expect(!model.isOffline)
        #expect(model.phase == .ready(.previewSala, anna))
        #expect(sessione.stato.withLock { $0.verifiche } == 2)
    }

    @Test("Se il PIN intanto è cambiato la postazione si blocca")
    func aStalePINLocksOnReconnect() async {
        let sessione = SessioneRete()
        let model = modello(sessione)
        await model.start()
        await model.unlock(staff: anna, pin: "1234")
        model.lock()
        sessione.imposta(.unavailable(nil))
        await model.unlock(staff: anna, pin: "1234")

        sessione.stato.withLock { $0.pin = "5678"; $0.guasto = nil }
        await model.reconnect()

        #expect(model.phase == .locked(.previewSala))
        #expect(accesso().verify(pin: "1234", staffID: anna.id) == .needsNetwork)
    }

    // MARK: La coda

    private func intento() -> OrderSubmissionIntent {
        OrderSubmissionIntent(
            id: UUID(), tableID: UUID(), covers: 1, waiterID: nil,
            lines: [EMOrderTaking.NewOrderLine(menuItemId: UUID(), quantity: 1)],
            createdAt: Date(timeIntervalSince1970: 1))
    }

    @Test("Una comanda partita in ritardo si stampa, una volta sola")
    func lateOrdersArePrintedOnce() async throws {
        let ricevuta = OrderSubmissionReceipt(orderID: UUID(), lines: [
            EMOrderTaking.OrderLine(EMCoreDomain.OrderLine(
                id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: "Pizza",
                unitPriceCents: 800, department: "cucina", vatRate: 10, quantity: 1,
                variants: [], note: nil, course: 1, status: .inviata, createdAt: .now))
        ])
        let coda = PreviewOrderOutbox()
        let raccolta = Raccolta()
        let model = modello(
            SessioneRete(), trasporto: .success(ricevuta), coda: coda,
            carta: CartaReparto { raccolta.aggiungi($0.map(\.department)); return [] })

        try await coda.persist(intento())
        await model.repairOrderDelivery()
        try await coda.persist(intento())
        await model.repairOrderDelivery()

        #expect(raccolta.valori == ["cucina"])
    }

    @Test("Una comanda in coda rifiutata non sparisce in silenzio")
    func rejectedLateOrdersAreReported() async throws {
        let coda = PreviewOrderOutbox()
        try await coda.persist(intento())
        let model = modello(
            SessioneRete(), trasporto: .failure(.rejected(OrderRejection(code: "P0001"))), coda: coda)

        await model.repairOrderDelivery()

        #expect(model.avvisiCoda.count == 1)
    }

    // MARK: Le copie

    @Test("Il menù e i listini tornano dalla copia solo se manca la rete")
    func theCatalogFallsBackOnlyWhenUnreachable() async throws {
        let listino = UUID(), piatto = UUID()
        let fresco = OrderCatalogSnapshot(menuItems: [], departments: ["cucina"], priceLists: [])
        _ = try await CachedOrderCatalog(
            base: CatalogoFinto(esito: .success(fresco), prezzi: [piatto: 900]), cache: cache
        ).snapshot()
        _ = try await CachedOrderCatalog(
            base: CatalogoFinto(esito: .success(fresco), prezzi: [piatto: 900]), cache: cache
        ).priceOverrides(listID: listino)

        let staccato = CachedOrderCatalog(
            base: CatalogoFinto(esito: .failure(.unavailable), prezzi: nil), cache: cache)
        #expect(try await staccato.snapshot() == fresco)
        #expect(try await staccato.priceOverrides(listID: listino) == [piatto: 900])
        await #expect(throws: OrderTakingDataFailure.unavailable) {
            try await staccato.priceOverrides(listID: UUID())
        }
        await #expect(throws: OrderTakingDataFailure.unauthorized) {
            try await CachedOrderCatalog(
                base: CatalogoFinto(esito: .failure(.unauthorized), prezzi: nil), cache: cache
            ).snapshot()
        }
    }

    @Test("I tavoli tornano dalla copia, e si dice che non sono aggiornati")
    func theFloorPlanFallsBackAsStale() async {
        let foto = FloorPlanSnapshot(
            rooms: [EMFloorPlan.Room(id: UUID(), name: "Sala", sort: 0)], tables: [])
        let ricevuti = await raccogli(CachedFloorPlan(
            base: SalaFinta(eventi: [.current(foto)]), cache: cache))
        #expect(ricevuti == [.current(foto)])

        let staccati = await raccogli(CachedFloorPlan(
            base: SalaFinta(eventi: [.stale(nil, .unavailable)]), cache: cache))
        #expect(staccati == [.stale(foto, .unavailable)])
    }

    @Test("Il personale torna dalla copia: senza elenco nessuno potrebbe entrare")
    func theStaffListFallsBack() async throws {
        let vero = try await CachedWorkforce(
            base: PreviewWorkforceAdminData(), cache: cache).active()
        let copia = try await CachedWorkforce(
            base: PreviewWorkforceAdminData(failure: .unavailable(nil)), cache: cache).active()
        #expect(copia == vero)
        await #expect(throws: AdminDataFailure.unauthenticated) {
            try await CachedWorkforce(
                base: PreviewWorkforceAdminData(failure: .unauthenticated), cache: cache).active()
        }
    }

    private func raccogli(_ sala: CachedFloorPlan) async -> [FloorPlanUpdate] {
        var tutti: [FloorPlanUpdate] = []
        for await evento in sala.updates() { tutti.append(evento) }
        return tutti
    }
}

private final class Raccolta: Sendable {
    private let contenuto = Mutex<[String]>([])
    var valori: [String] { contenuto.withLock { $0 } }
    func aggiungi(_ nuovi: [String]) { contenuto.withLock { $0 += nuovi } }
}

private struct CatalogoFinto: OrderCatalogData {
    let esito: Result<OrderCatalogSnapshot, OrderTakingDataFailure>
    let prezzi: [UUID: Int]?
    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot { try esito.get() }
    func priceOverrides(listID: UUID) async throws(OrderTakingDataFailure) -> [UUID: Int] {
        guard let prezzi else { throw .unavailable }
        return prezzi
    }
}

private struct SalaFinta: FloorPlanData {
    let eventi: [FloorPlanUpdate]
    func updates() -> AsyncStream<FloorPlanUpdate> {
        AsyncStream { continuation in
            eventi.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }
}
