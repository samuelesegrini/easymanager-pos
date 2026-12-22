import Foundation
import Synchronization
import Testing
import EMCoreDomain
import EMOrderTaking
@testable import EasyManager

/// Un registro che ricorda cosa gli si è chiesto, e rifiuta come gli si dice.
private final class ContoRegistrato: RegisterData {
    struct Storno: Equatable { let riga: UUID; let quantita: Int; let motivo: String }
    struct Mossa: Equatable { let tavolo: UUID; let unione: Bool }

    let righe: [EMCoreDomain.OrderLine]
    let guasto: AdminDataFailure?
    let storni = Mutex<[Storno]>([])
    let mosse = Mutex<[Mossa]>([])

    init(righe: [EMCoreDomain.OrderLine], guasto: AdminDataFailure? = nil) {
        self.righe = righe
        self.guasto = guasto
    }

    func todayRevenueCents() async throws(AdminDataFailure) -> Int { 0 }
    func lines(orderID: UUID) async throws(AdminDataFailure) -> [EMCoreDomain.OrderLine] { righe }
    func cancelOrder(_ orderID: UUID) async throws(AdminDataFailure) {}
    func voidLine(_ lineID: UUID, quantity: Int, reason: String) async throws(AdminDataFailure) {
        if let guasto { throw guasto }
        storni.withLock { $0.append(Storno(riga: lineID, quantita: quantity, motivo: reason)) }
    }
    func moveOrder(
        _ orderID: UUID, toTable tableID: UUID, merging: Bool
    ) async throws(AdminDataFailure) -> UUID {
        if let guasto { throw guasto }
        mosse.withLock { $0.append(Mossa(tavolo: tableID, unione: merging)) }
        return orderID
    }
    func suspendedOrders(customerID: UUID) async throws(AdminDataFailure) -> [EMCoreDomain.Order] { [] }
}

private final class CartaRaccolta: Sendable {
    let biglietti = Mutex<[OrderPrintTicket]>([])
    let mancati: [String]
    init(mancati: [String] = []) { self.mancati = mancati }

    var carta: CartaReparto {
        CartaReparto { tickets in
            self.biglietti.withLock { $0 += tickets }
            return self.mancati
        }
    }
}

private func riga(
    _ nome: String, quantita: Int = 1, reparto: String = "cucina",
    stato: EMCoreDomain.OrderLineStatus = .inviata, id: UUID = UUID(), padre: UUID? = nil
) -> EMCoreDomain.OrderLine {
    EMCoreDomain.OrderLine(
        id: id, orderId: UUID(), menuItemId: UUID(), itemName: nome,
        unitPriceCents: padre == nil ? 1_000 : 0, department: reparto, vatRate: 10,
        quantity: quantita, variants: [], note: nil, course: 1, status: stato,
        createdAt: Date(timeIntervalSince1970: 0), parentLineId: padre
    )
}

private func tavolo(_ nome: String, occupato: Bool, banco: Bool = false) -> TableStatus {
    TableStatus(
        tableId: UUID(), roomId: UUID(), name: nome, seats: 4, posX: 0, posY: 0,
        shape: "square", orderId: occupato ? UUID() : nil, covers: occupato ? 2 : nil,
        openedAt: nil, occupied: occupato, isCounter: banco
    )
}

private func persona(_ permessi: [String]) throws -> Staff {
    try JSONDecoder().decode(Staff.self, from: JSONSerialization.data(withJSONObject: [
        "id": UUID().uuidString, "name": "Anna", "permissions": permessi, "active": true
    ] as [String: Any]))
}

@MainActor
@Suite("Comanda")
struct ComandaModelTests {
    private func modello(
        conto: ContoRegistrato,
        carta: CartaRaccolta = CartaRaccolta(),
        tavoli: [TableStatus] = [],
        inCoda: Int? = 0
    ) throws -> ComandaModel {
        ComandaModel(
            tavolo: tavolo("7", occupato: true),
            staff: try persona(["annulla_conto"]),
            register: conto,
            floor: PreviewFloorAdminData(
                layoutValue: FloorLayout(rooms: [], tables: tavoli)),
            inCoda: { inCoda },
            carta: carta.carta
        )
    }

    @Test("Le scelte di un menù stanno sotto il loro menù")
    func choicesHangUnderTheirMenu() async throws {
        let menu = UUID()
        let model = try modello(conto: ContoRegistrato(righe: [
            riga("Menù pranzo", id: menu), riga("Lasagne", padre: menu), riga("Acqua")
        ]))

        await model.carica()

        #expect(model.voci.map(\.riga.itemName) == ["Acqua", "Menù pranzo"])
        #expect(model.voci.last?.scelte.map(\.itemName) == ["Lasagne"])
        #expect(model.totaleRigheCents == 2_000)
    }

    @Test("Lo storno avvisa ogni reparto con i pezzi tolti, non con tutti")
    func voidingTellsEveryDepartment() async throws {
        let menu = UUID()
        let conto = ContoRegistrato(righe: [
            riga("Menù", quantita: 2, id: menu),
            riga("Birra", quantita: 4, reparto: "bar", padre: menu)
        ])
        let carta = CartaRaccolta()
        let model = try modello(conto: conto, carta: carta)
        await model.carica()

        #expect(await model.storna(try #require(model.voci.first), quantita: 1, motivo: " errore "))

        #expect(conto.storni.withLock { $0 } == [.init(riga: menu, quantita: 1, motivo: "errore")])
        let biglietti = carta.biglietti.withLock { $0 }
        #expect(biglietti.map(\.department) == ["bar", "cucina"])
        #expect(biglietti.map { $0.lines.first?.quantity } == [2, 1])
        #expect(model.conferma != nil)
    }

    @Test("Un piatto già servito si toglie dal conto senza fermare la cucina")
    func servedDishesPrintNothing() async throws {
        let carta = CartaRaccolta()
        let model = try modello(
            conto: ContoRegistrato(righe: [riga("Pizza", stato: .servita)]), carta: carta)
        await model.carica()

        #expect(await model.storna(try #require(model.voci.first), quantita: 1, motivo: "errore"))
        #expect(carta.biglietti.withLock { $0.isEmpty })
    }

    @Test("Senza motivo, o con troppi pezzi, non si chiede nemmeno")
    func invalidVoidsNeverReachTheServer() async throws {
        let conto = ContoRegistrato(righe: [riga("Pizza")])
        let model = try modello(conto: conto)
        await model.carica()
        let voce = try #require(model.voci.first)

        #expect(await !model.storna(voce, quantita: 1, motivo: "  "))
        #expect(await !model.storna(voce, quantita: 2, motivo: "errore"))
        #expect(conto.storni.withLock { $0.isEmpty })
    }

    @Test("Con comande in coda, o una coda illeggibile, il conto non si tocca", arguments: [1, nil])
    func aPendingQueueBlocksChanges(inCoda: Int?) async throws {
        let conto = ContoRegistrato(righe: [riga("Pizza")])
        let model = try modello(conto: conto, inCoda: inCoda)
        await model.carica()

        #expect(await !model.storna(try #require(model.voci.first), quantita: 1, motivo: "errore"))
        #expect(await !model.sposta(su: tavolo("9", occupato: false)))
        #expect(conto.storni.withLock { $0.isEmpty })
        #expect(conto.mosse.withLock { $0.isEmpty })
        #expect(model.avviso?.contains("rete") == true)
        #expect(!model.inCorso)
    }

    @Test("Un rifiuto si spiega a parole, senza stampare niente")
    func refusalsAreExplained() async throws {
        let carta = CartaRaccolta()
        let model = try modello(
            conto: ContoRegistrato(righe: [riga("Pizza")], guasto: .rejected("23514")), carta: carta)
        await model.carica()

        #expect(await !model.storna(try #require(model.voci.first), quantita: 1, motivo: "errore"))
        #expect(model.avviso?.contains("23514") == false)
        #expect(carta.biglietti.withLock { $0.isEmpty })
    }

    @Test("L'unione si chiede solo su un tavolo occupato, e il banco non si propone")
    func movingDeclaresWhatWasShown() async throws {
        let libero = tavolo("9", occupato: false), occupato = tavolo("10", occupato: true)
        let conto = ContoRegistrato(righe: [riga("Pizza")])
        let model = try modello(
            conto: conto, tavoli: [occupato, libero, tavolo("B1", occupato: false, banco: true)])
        await model.carica()

        #expect(model.destinazioni.map(\.name) == ["9", "10"])
        #expect(await model.sposta(su: libero))
        #expect(await model.sposta(su: occupato))
        #expect(conto.mosse.withLock { $0 } == [
            .init(tavolo: libero.tableId, unione: false),
            .init(tavolo: occupato.tableId, unione: true)
        ])
    }

    @Test("Se la carta non esce lo storno resta fatto, e si dice chi avvisare")
    func aFailedPrintIsAWarningOnly() async throws {
        let model = try modello(
            conto: ContoRegistrato(righe: [riga("Pizza")]), carta: CartaRaccolta(mancati: ["cucina"]))
        await model.carica()

        #expect(await model.storna(try #require(model.voci.first), quantita: 1, motivo: "errore"))
        #expect(model.avviso?.contains("cucina") == true)
    }
}
