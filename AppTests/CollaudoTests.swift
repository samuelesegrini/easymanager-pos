import Foundation
import Synchronization
import Testing
import EMCheckout
import EMCore
import EMCoreDomain
import EMFloorPlan
import EMKitchenDisplay
import EMMoney
import EMOrderTaking
@testable import EasyManager

// Un servizio intero con i pezzi veri dell'app: Supabase locale, i driver, e gli
// apparecchi di `scripts/locale_finto.py`. Parte solo con `scripts/collaudo.sh`.
private let collaudo = ProcessInfo.processInfo.environment["EM_COLLAUDO"] == "1"

// MARK: - Il locale

/// Gli apparecchi finti, visti dalla loro pagina di regia.
private enum Locale {
    struct Foglio: Decodable {
        let tipo: String
        let testo: String
        let totale: Int?
        let numero: String?
        let vendite: Int?
        let resi: Int?
    }
    struct Apparecchio: Decodable { let fogli: [Foglio] }

    private static func chiedi(_ percorso: String, _ metodo: String = "GET") async throws -> Data {
        var richiesta = URLRequest(url: try #require(URL(string: "http://127.0.0.1:8059\(percorso)")))
        richiesta.httpMethod = metodo
        return try await URLSession.shared.data(for: richiesta).0
    }

    static func azzera() async throws { _ = try await chiedi("/azzera", "POST") }
    static func guasto(_ chi: String, _ modo: String) async throws {
        _ = try await chiedi("/guasto?chi=\(chi)&modo=\(modo)", "POST")
    }
    static func fogli(_ chi: String, _ tipo: String? = nil) async throws -> [Foglio] {
        let stato = try JSONDecoder().decode([String: Apparecchio].self, from: try await chiedi("/stato"))
        return try #require(stato[chi]).fogli.filter { tipo == nil || $0.tipo == tipo }
    }
}

private final class Memoria: SecretStore {
    private let dato = Mutex<Data?>(nil)
    func load() -> Data? { dato.withLock { $0 } }
    func save(_ data: Data) { dato.withLock { $0 = data } }
}

/// Un iPad: la sua sessione, la sua coda su disco, la persona che ci lavora.
@MainActor
private struct IPad {
    let app: AppModel
    let persona: Staff
    var data: AppData { app.data }

    init(_ email: String, _ nome: String, _ pin: String, porta: Int = 54321) async throws {
        let ambiente = EMCoreHostConfiguration.resolve(environment: [
            "EM_SUPABASE_URL": "http://127.0.0.1:\(porta)", "EM_IT": "1",
        ])
        let client = try EMCoreClient.live(configuration: ambiente)
        let cartella = URL.temporaryDirectory.appending(path: "collaudo-\(UUID().uuidString)")
        let cache = FileCache(directory: cartella.appending(path: "copie"))
        let data = AppData(client: client, cache: cache)
        app = AppModel(
            session: EMCoreAppSession(session: client.station),
            orderDelivery: OrderDelivery(
                outbox: FileOrderOutbox(directory: cartella.appending(path: "coda")),
                transport: EMCoreOrderTransport(orders: client.orders)),
            data: data,
            offline: OfflineAccess(cache: cache, secrets: Memoria(), fingerprint: { $0 + $1 }),
            carta: .live(devices: data.hardware))
        await app.configure(email: email, password: "dev-password")
        try #require(app.lastError == nil)
        persona = try #require(try await data.staff.active().first { $0.name == nome })
        await app.unlock(staff: persona, pin: pin)
        guard case .ready = app.phase else {
            Issue.record("\(nome) non è entrato: \(app.lastError ?? "")")
            return
        }
    }

    static func sala(porta: Int = 54321) async throws -> IPad {
        try await IPad("sala1@dev.local", "Mario", "1111", porta: porta)
    }
    static func cassa() async throws -> IPad { try await IPad("cassa@dev.local", "Anna", "2222") }

    // MARK: Sala

    func tavolo(_ nome: String) async throws -> TableStatus {
        try #require(try await data.floor.openTables().first { $0.name == nome })
    }

    func flusso() async -> SalaFlowModel {
        let flusso = SalaFlowModel(staff: persona, dependencies: .live(
            orderTaking: data.orderTaking, delivery: app.orderDelivery, devices: data.hardware,
            buildRegistry: { await HardwareComposer.buildRegistry(from: $0) }))
        await flusso.load()
        return flusso
    }

    /// Batte una comanda come fa la schermata della sala.
    @discardableResult
    func ordina(
        _ piatti: [(nome: String, quantita: Int, portata: Int)], al tavolo: TableStatus, coperti: Int = 2
    ) async throws -> SalaFlowModel {
        let flusso = await flusso()
        let servito = TavoloServito(tavolo)
        await flusso.prepareTable(servito)
        let bozza = OrderDraft()
        for piatto in piatti {
            let voce = try #require(flusso.pricedItems.first { $0.name == piatto.nome })
            #expect(bozza.add(voce, quantity: piatto.quantita, course: piatto.portata))
        }
        await flusso.send(draft: bozza, table: servito, covers: coperti)
        return flusso
    }

    func comanda(_ tavolo: TableStatus) -> ComandaModel {
        ComandaModel(
            tavolo: tavolo, staff: persona, register: data.register, floor: data.floor,
            inCoda: { [coda = app.orderDelivery] in try? await coda.pendingCount() },
            carta: .live(devices: data.hardware))
    }

    // MARK: Cassa

    /// Il conto come lo apre `CassaView`.
    func conto(_ ordine: UUID) async throws -> CheckoutModel {
        let hardware = await CheckoutHardware.from(HardwareComposer.build(from: try await data.hardware.active()))
        let conto = data.checkout.model(
            orderID: ordine, staffID: persona.id, fiscal: hardware.fiscal ?? RegistratoreAssente(),
            terminals: hardware.terminals, configuration: hardware.configurazione)
        await conto.load()
        return conto
    }

    func documenti(_ ordine: UUID) async throws -> [EMCoreDomain.FiscalDocument] {
        try await data.fiscalDocuments.documents(from: .now, to: .now).filter { $0.orderId == ordine }
    }

    func reso(di documento: EMCoreDomain.FiscalDocument) async -> ResoModel {
        let reso = ResoModel(
            registry: data.checkout.payments, devices: data.hardware, bills: data.checkout.bills,
            documento: documento, staffID: persona.id)
        await reso.carica()
        return reso
    }
}

@MainActor
private func finche(_ secondi: Double = 15, _ condizione: () async throws -> Bool) async throws -> Bool {
    let fine = ContinuousClock.now + .seconds(secondi)
    while ContinuousClock.now < fine {
        if try await condizione() { return true }
        try await Task.sleep(for: .milliseconds(200))
    }
    return false
}

// MARK: - Le prove

@MainActor
@Suite("Collaudo", .serialized, .enabled(if: collaudo))
struct CollaudoTests {
    /// Gli apparecchi del seed diventano quelli finti, dalla stessa schermata
    /// Hardware che userà chi installa.
    init() async throws {
        try await Locale.azzera()
        let ufficio = try await IPad("admin@dev.local", "Titolare", "9999")
        let righe = try await ufficio.data.hardware.all()
        let porte = ["Cassa fiscale": 8050, "Stampante cucina": 8051, "Stampante pizzeria": 8052, "Stampante bar": 8053]
        for riga in righe {
            guard let porta = porte[riga.name], riga.host != "127.0.0.1:\(porta)" else { continue }
            try await ufficio.data.hardware.save(DeviceConfiguration(
                id: riga.id, name: riga.name, kind: riga.kind, driver: riga.driver,
                host: "127.0.0.1:\(porta)", department: riga.department, active: true,
                opensDrawer: riga.kind == "fiscal_register"))
        }
        if !righe.contains(where: { $0.name == "POS" }) {
            try await ufficio.data.hardware.save(DeviceConfiguration(
                id: UUID(), name: "POS", kind: "payment_terminal", driver: "ecr17", host: "127.0.0.1:8054",
                department: nil, active: true, terminalId: "12345678", cashRegisterId: "1"))
            try await ufficio.data.hardware.save(DeviceConfiguration(
                id: UUID(), name: "Preconti", kind: "receipt_printer", driver: "escpos", host: "127.0.0.1:8055",
                department: nil, active: true, printsBill: true))
        }
    }

    @Test("Una serata intera: comanda, cucina, conto, pagamento misto, chiusura e quadratura")
    func serata() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        let cucina = try await IPad("cucina@dev.local", "Mario", "1111")

        let primaNota = PrimaNotaModel(data: cassa.data.primaNota, workforce: cassa.data.staff, devices: cassa.data.hardware)
        await primaNota.carica()
        if let vecchia = primaNota.sessione {
            try await cassa.data.primaNota.chiudi(sessionID: vecchia.id, conteggio: CashCount(cashCents: 0))
            await primaNota.carica()
        }
        #expect(await primaNota.apri(fondoCents: 10_000))

        let schermo = KitchenBoard(data: cucina.data.kitchen, department: "cucina")
        let ascolto = Task { await schermo.start() }
        defer { schermo.stop(); ascolto.cancel() }

        // La comanda: l'antipasto parte, la pizza aspetta.
        var tavolo = try await sala.tavolo("1")
        let invio = try await sala.ordina([("Bruschetta", 2, 1), ("Margherita", 1, 2)], al: tavolo)
        #expect(invio.lastError == nil)
        #expect(invio.lastMessage?.contains("aspettano la tua chiamata") == true)
        #expect(try await Locale.fogli("cucina").count == 1)
        #expect(try await Locale.fogli("pizzeria").first?.testo.contains("ASPETTA") == true)
        tavolo = try await sala.tavolo("1")
        let ordine = try #require(tavolo.orderId)

        // La cucina la vede senza toccare niente, e il pronto torna in sala.
        #expect(try await finche { schermo.lines.contains { $0.orderId == ordine } }, "\(schermo.lastError ?? "nessun errore")")
        let bruschette = try #require(schermo.lines.first { $0.orderId == ordine })
        await schermo.advance(bruschette)
        #expect(try await finche { schermo.lines.first { $0.id == bruschette.id }?.status == .inPreparazione })
        await schermo.advance(try #require(schermo.lines.first { $0.id == bruschette.id }))
        #expect(try await finche { try await sala.tavolo("1").readyCount == 1 })

        let comanda = sala.comanda(tavolo)
        await comanda.carica()
        #expect(comanda.prossimaPortata == 2)
        #expect(await comanda.chiama(portata: 2))
        #expect(comanda.avviso == nil)
        #expect(try await Locale.fogli("pizzeria").last?.testo.contains("VIA") == true)

        // Il preconto dice la stessa cifra del conto.
        let preconto = PrecontoModel(data: sala.data.preconto, devices: sala.data.hardware)
        #expect(await preconto.stampa(orderID: ordine, tavolo: "1"))
        #expect(try await Locale.fogli("preconti").last?.testo.contains("21,00") == true)
        #expect(try await sala.tavolo("1").billRequestedAt != nil)

        // Il conto: uno sconto, parte in contanti e parte sul POS.
        let conto = try await cassa.conto(ordine)
        #expect(conto.bill.total == Money(cents: 2_100))
        _ = await conto.applyDiscount(Money(cents: 100), reason: "Cliente abituale")
        _ = await conto.takeCash(Money(cents: 500))
        #expect(await conto.takeRemainingElectronic() != .cancelled)
        #expect(conto.lastFailure == nil)
        #expect(try await Locale.fogli("pos").last?.totale == 1_500)
        let scontrino = try await conto.settle()
        #expect(!scontrino.needsReconciliation)
        #expect(try await Locale.fogli("cassa", "scontrino").map(\.totale) == [2_000])
        #expect(try await sala.tavolo("1").occupied == false)

        // Chiusura della RT e quadratura: tornano al centesimo.
        let chiusura = ChiusuraGiornataModel(
            devices: cassa.data.hardware, documenti: cassa.data.fiscalDocuments)
        await chiusura.carica()
        await chiusura.rapportoX()
        await chiusura.chiusura()
        #expect(chiusura.errore == nil)
        #expect(!chiusura.annotazioneInSospeso)
        #expect(try await cassa.documenti(ordine).allSatisfy { $0.transmissionStatus == .sconosciuto })
        let documenti = DocumentiModel(fiscalLedger: cassa.data.fiscalDocuments, devices: cassa.data.hardware)
        await documenti.verificaInvio()
        // Con due collaudi nello stesso giorno la RT non dice a quale chiusura si
        // riferisce: l'esito vale solo per la prima.
        let chiusure = try await cassa.data.fiscalDocuments.latestClosings(limit: 2)
        let sola = chiusure.count == 1 || FiscalDocument.day(chiusure[1].closedAt) != FiscalDocument.day(.now)
        #expect(try await cassa.documenti(ordine).allSatisfy {
            $0.transmissionStatus == (sola ? .ok : .sconosciuto)
        })
        let zeta = try #require(try await Locale.fogli("cassa", "chiusura").last)
        await primaNota.carica()
        let attesi = try #require(primaNota.totali)
        #expect(attesi.expectedCashCents == 10_500)
        #expect(attesi.expectedPosCents == 1_500)
        #expect(attesi.expectedFiscalCents == zeta.vendite)
        #expect(await primaNota.chiudi(CashCount(cashCents: 10_500, posCents: 1_500, fiscalCents: zeta.vendite)))
    }

    @Test("La RT stampa ma la risposta si perde: non esce un secondo scontrino")
    func scontrinoSenzaRisposta() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        try await sala.ordina([("Tagliere", 1, 1)], al: sala.tavolo("2"))
        let ordine = try #require(try await sala.tavolo("2").orderId)
        let conto = try await cassa.conto(ordine)
        _ = await conto.takeRemainingCash()

        try await Locale.guasto("cassa", "muto")
        await #expect(throws: CheckoutFailure.fiscalOutcomeUnknown) { try await conto.settle() }
        #expect(conto.fiscalOutcomeUnknown)
        try await Locale.guasto("cassa", "ok")

        // Chi è alla cassa legge il numero sulla carta e lo registra.
        let foglio = try #require(try await Locale.fogli("cassa", "scontrino").last)
        _ = try await conto.recordPrintedReceipt(documentNumber: try #require(foglio.numero))
        #expect(try await Locale.fogli("cassa", "scontrino").count == 1)
        #expect(try await cassa.documenti(ordine).map(\.totalCents) == [1_400])
        #expect(try await sala.tavolo("2").occupied == false)
    }

    @Test("Con la RT spenta il conto si chiude e resta da regolarizzare")
    func rtSpenta() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        try await sala.ordina([("Diavola", 1, 1)], al: sala.tavolo("3"))
        let ordine = try #require(try await sala.tavolo("3").orderId)
        try await Locale.guasto("cassa", "spento")
        let conto = try await cassa.conto(ordine)
        _ = await conto.takeRemainingCash()
        await #expect(throws: CheckoutFailure.self) { try await conto.settle() }
        #expect(conto.canCloseWithoutReceipt)
        try await conto.closeWithoutReceipt(reason: "RT spenta")
        #expect(try await sala.tavolo("3").occupied == false)

        let sospesa = try #require(try await cassa.data.regolarizzazione.inEmergenza().first { $0.orderId == ordine })
        try await cassa.data.regolarizzazione.regolarizza(documentID: sospesa.id, riferimento: "Portale")
        #expect(try await cassa.data.regolarizzazione.inEmergenza().allSatisfy { $0.orderId != ordine })
    }

    @Test("Il POS incassa ma la risposta si perde: si verifica, e il cliente paga una volta")
    func posSenzaRisposta() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        try await sala.ordina([("Diavola", 2, 1)], al: sala.tavolo("4"))
        let ordine = try #require(try await sala.tavolo("4").orderId)
        let conto = try await cassa.conto(ordine)
        try await Locale.guasto("pos", "muto")
        _ = await conto.takeRemainingElectronic()
        #expect(conto.pendingTerminalPayment != nil)
        try await Locale.guasto("pos", "ok")

        // L'iPad si riapre: il pagamento in sospeso è ancora lì.
        let riaperto = try await cassa.conto(ordine)
        #expect(riaperto.pendingTerminalPayment != nil)
        _ = await riaperto.verifyPendingTerminalPayment()
        #expect(riaperto.pendingTerminalPayment == nil)
        #expect(riaperto.payments.map(\.amountCents) == [2_000])
        #expect(try await Locale.fogli("pos", "pagamento").count == 1)
        _ = try await riaperto.settle()
    }

    @Test("Il POS rifiuta la carta: il conto resta da pagare e si passa ai contanti")
    func cartaRifiutata() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        try await sala.ordina([("Spritz", 1, 1)], al: sala.tavolo("4"))
        let conto = try await cassa.conto(try #require(try await sala.tavolo("4").orderId))
        try await Locale.guasto("pos", "rifiuta")
        _ = await conto.takeRemainingElectronic()
        #expect(conto.pendingTerminalPayment == nil)
        #expect(conto.payments.isEmpty)
        _ = await conto.takeRemainingCash()
        _ = try await conto.settle()
    }

    /// `spento` è il Wi-Fi caduto, `fermo` è peggio: agganciato, ma Internet non
    /// risponde e nessuno lo dice all'iPad.
    @Test("Senza Wi-Fi la comanda aspetta, poi parte una volta sola e si stampa",
          arguments: [("spento", 5), ("fermo", 20)])
    func senzaRete(guasto: String, secondi: Int) async throws {
        let sala = try await IPad.sala(porta: 8056)
        let tavolo = try await sala.tavolo("D1")
        let flusso = await sala.flusso()
        try await Locale.guasto("rete", guasto)
        let bozza = OrderDraft()
        #expect(bozza.add(try #require(flusso.pricedItems.first { $0.name == "Bruschetta" })))
        // Chi prende l'ordine non aspetta la rete.
        let attesa = await ContinuousClock().measure {
            #expect(await flusso.send(draft: bozza, table: TavoloServito(tavolo), covers: 2))
        }
        #expect(attesa < .seconds(secondi))
        #expect(try await sala.app.orderDelivery.pendingCount() == 1)
        await sala.app.reconnect()
        #expect(sala.app.isOffline)

        try await Locale.guasto("rete", "ok")
        #expect(try await finche { await sala.app.reconnect(); return !sala.app.isOffline })
        #expect(try await sala.app.orderDelivery.pendingCount() == 0)
        let righe = try await sala.data.register.lines(orderID: try #require(try await sala.tavolo("D1").orderId))
        #expect(righe.map(\.itemName) == ["Bruschetta"])
        #expect(try await Locale.fogli("cucina").count == 1)

        let cassa = try await IPad.cassa()
        let conto = try await cassa.conto(try #require(try await cassa.tavolo("D1").orderId))
        _ = await conto.takeRemainingCash()
        _ = try await conto.settle()
    }

    @Test("La cucina ritrova le comande battute mentre il suo Wi-Fi era giù")
    func cucinaSenzaRete() async throws {
        let sala = try await IPad.sala()
        let cucina = try await IPad("cucina@dev.local", "Mario", "1111", porta: 8056)
        let schermo = KitchenBoard(data: cucina.data.kitchen, department: "cucina")
        await schermo.start()
        defer { schermo.stop() }

        try await Locale.guasto("rete", "spento")
        try await sala.ordina([("Bruschetta", 1, 1)], al: sala.tavolo("4"))
        let ordine = try #require(try await sala.tavolo("4").orderId)
        #expect(!schermo.lines.contains { $0.orderId == ordine })
        // Un tocco al passe rilegge, e qui ricomincia l'ascolto senza rete.
        let tocco = Task { await schermo.start() }
        try await Task.sleep(for: .seconds(1))

        // Nessuno tocca lo schermo: torna la rete, e la comanda si vede.
        try await Locale.guasto("rete", "ok")
        #expect(try await finche(30) { schermo.lines.contains { $0.orderId == ordine } })
        await tocco.value

        let cassa = try await IPad.cassa()
        let conto = try await cassa.conto(ordine)
        _ = await conto.takeRemainingCash()
        _ = try await conto.settle()
    }

    @Test("La comanda arriva ma la risposta si perde: il reinvio non la raddoppia")
    func comandaSenzaRisposta() async throws {
        let sala = try await IPad.sala(porta: 8056)
        let tavolo = try await sala.tavolo("D2")
        let flusso = await sala.flusso()
        let bozza = OrderDraft()
        #expect(bozza.add(try #require(flusso.pricedItems.first { $0.name == "Tagliere" })))
        try await Locale.guasto("rete", "muto")
        _ = await flusso.send(draft: bozza, table: TavoloServito(tavolo), covers: 2)
        try await Locale.guasto("rete", "ok")
        #expect(try await finche {
            await sala.app.reconnect()
            return try await sala.app.orderDelivery.pendingCount() == 0
        })
        let righe = try await sala.data.register.lines(orderID: try #require(try await sala.tavolo("D2").orderId))
        #expect(righe.map(\.quantity) == [1])
        #expect(try await Locale.fogli("cucina").count == 1)
    }

    @Test("Stampante senza carta: la comanda è salva e si ristampa")
    func cartaFinita() async throws {
        let sala = try await IPad.sala()
        try await Locale.guasto("bar", "carta")
        let flusso = try await sala.ordina([("Caffè", 2, 1)], al: sala.tavolo("2"))
        #expect(flusso.lastPrintFailures.map(\.department) == ["bar"])
        try await Locale.guasto("bar", "ok")
        await flusso.reprintFailedTickets()
        #expect(flusso.lastPrintFailures.isEmpty)
        #expect(try await Locale.fogli("bar").count == 1)
    }

    @Test("Storno e tavolo spostato: il conto segue, i reparti lo leggono")
    func stornoESpostamento() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        try await sala.ordina([("Diavola", 3, 1)], al: sala.tavolo("3"))
        let comanda = cassa.comanda(try await cassa.tavolo("3"))
        await comanda.carica()
        #expect(await comanda.storna(try #require(comanda.voci.first), quantita: 1, motivo: "Sbagliata"))
        #expect(try await Locale.fogli("pizzeria").last?.testo.contains("STORNO") == true)
        #expect(await comanda.sposta(su: try await cassa.tavolo("1")))
        let conto = try await cassa.conto(try #require(try await cassa.tavolo("1").orderId))
        #expect(conto.bill.total == Money(cents: 2_000))
        #expect(try await cassa.tavolo("3").occupied == false)
        _ = await conto.takeRemainingCash()
        _ = try await conto.settle()
    }

    @Test("Un reso su un conto scontato non restituisce più di quanto è stato pagato")
    func resoConSconto() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        try await sala.ordina([("Diavola", 2, 1)], al: sala.tavolo("3"))
        let ordine = try #require(try await sala.tavolo("3").orderId)
        let conto = try await cassa.conto(ordine)
        await conto.applyDiscount(Money(cents: 300), reason: "Attesa")
        #expect(conto.lastFailure == nil)
        _ = await conto.takeRemainingCash()
        _ = try await conto.settle()

        let scontrino = try #require(try await cassa.documenti(ordine).first { $0.kind == .scontrino })
        let reso = await cassa.reso(di: scontrino)
        for riga in reso.righe { reso.quantita[riga.id] = riga.refundable }
        await reso.emetti()
        #expect(reso.fatto)
        #expect(try await Locale.fogli("cassa", "reso").map(\.totale) == [1_700])
        #expect(try await cassa.documenti(ordine).allSatisfy { $0.vatBreakdown?.map(\.rate) == [10] })
    }

    @Test("Lo stesso piatto non si rende due volte")
    func resoDoppio() async throws {
        let sala = try await IPad.sala(), cassa = try await IPad.cassa()
        try await sala.ordina([("Tagliere", 1, 1)], al: sala.tavolo("3"))
        let ordine = try #require(try await sala.tavolo("3").orderId)
        let conto = try await cassa.conto(ordine)
        _ = await conto.takeRemainingCash()
        _ = try await conto.settle()
        let scontrino = try #require(try await cassa.documenti(ordine).first { $0.kind == .scontrino })
        for _ in 1...2 {
            let reso = await cassa.reso(di: scontrino)
            for riga in reso.righe { reso.quantita[riga.id] = riga.refundable }
            await reso.emetti()
        }
        #expect(try await Locale.fogli("cassa", "reso").map(\.totale) == [1_400])
    }
}
