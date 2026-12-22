import Foundation
import Testing
import EMCheckout
import EMCoreDomain
import EMHardwareKit
import EMOrderTaking
@testable import EasyManager

private let tavolo = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!

private func riga(
    _ nome: String, prezzo: Int, quantita: Int = 1, portata: Int = 1,
    id: UUID = UUID(), di padre: UUID? = nil, varianti: [EMCoreDomain.OrderVariant] = [], nota: String? = nil
) -> EMCoreDomain.OrderLine {
    EMCoreDomain.OrderLine(id: id, orderId: tavolo, menuItemId: UUID(), itemName: nome,
              unitPriceCents: prezzo, department: "cucina", vatRate: 10, quantity: quantita,
              variants: varianti, note: nota, course: portata, status: .servita,
              createdAt: Date(timeIntervalSince1970: 0), parentLineId: padre)
}

private func conto(_ righe: [EMCoreDomain.OrderLine], coperti: Int = 2, sconto: Int = 0) -> OrderBill {
    OrderBill(
        order: EMCoreDomain.Order(id: tavolo, tableId: UUID(), channel: .sala, covers: coperti,
                     coverChargeCents: 250, waiterId: nil, status: .aperto,
                     openedAt: Date(timeIntervalSince1970: 0), closedAt: nil,
                     discountCents: sconto),
        lines: righe)
}

/// Fra il database e la RT una riga passa per due vocabolari: se l'aliquota si
/// perde per strada, tutto va sul reparto di riserva e si dichiara il 22%.
@Test("L'aliquota del piatto arriva fino al reparto della RT")
func theVATRateReachesTheRegister() throws {
    let righe = [riga("Carbonara", prezzo: 1_200)].map(EMOrderTaking.OrderLine.init)
    let scontrino = try buildFiscalReceipt(
        bill: Bill(lines: righe, covers: 0, coverChargeCents: 0, discountCents: 0), payments: [])
    #expect(checkoutVATBreakdown(of: scontrino.lines).map(\.rate) == [10])
}

/// Il foglio che va al tavolo: quello che c'è scritto è quello che il cliente paga.
@Suite("Preconto")
struct PrecontoTests {
    private let ora = Date(timeIntervalSince1970: 1_766_430_000)

    private func testo(_ bill: OrderBill, locale: VenueSettings = VenueSettings()) -> [String] {
        Preconto.documento(bill, tavolo: "12", locale: locale, ora: ora).lines.map(\.text)
    }

    @Test("La scritta non fiscale c'è sempre, in testa e in fondo")
    func itAlwaysSaysItIsNotFiscal() {
        let righe = testo(conto([riga("Carbonara", prezzo: 1_200)]),
                          locale: VenueSettings(name: "", billFooter: ""))
        #expect(righe.prefix(3).contains("NON FISCALE"))
        #expect(righe.suffix(3).contains("DOCUMENTO NON FISCALE"))
    }

    @Test("Il totale è righe più coperto meno sconto")
    func theTotalMatchesTheServer() {
        let bill = conto([riga("Carbonara", prezzo: 1_200, quantita: 2)], coperti: 2, sconto: 300)
        #expect(Preconto.totale(bill) == 2_400 + 500 - 300)
        let righe = testo(bill)
        #expect(righe.contains("TOTALE 26,00"))
        #expect(righe.contains { $0.hasPrefix("2 x Coperto") && $0.hasSuffix(" 5,00") })
        #expect(righe.contains { $0.hasPrefix("Sconto") && $0.hasSuffix("-3,00") })
    }

    @Test("Gli importi stanno in colonna e un nome lungo non si taglia")
    func amountsAreRightAligned() {
        #expect(Preconto.voce("1 x Acqua", cents: 250).map(\.text.count) == [Preconto.colonne])
        let lunga = Preconto.voce(String(repeating: "a", count: 40), cents: 1_250)
        #expect(lunga.count == 2)
        #expect(lunga[1].text.count == Preconto.colonne)
    }

    @Test("Le scelte di un menù stanno sotto il loro menù, senza prezzo")
    func comboChoicesFollowTheirMenu() throws {
        let menu = UUID()
        let righe = testo(conto([
            riga("Tiramisù", prezzo: 0, portata: 3, di: menu),
            riga("Caffè", prezzo: 150, portata: 4),
            riga("Menù pranzo", prezzo: 1_500, id: menu, nota: "senza glutine"),
        ]))
        let posizione = try #require(righe.firstIndex { $0.hasPrefix("1 x Menù pranzo") })
        #expect(righe[posizione + 1] == "  1 x Tiramisù")
        #expect(righe[posizione + 2].hasPrefix("1 x Caffè"))
        // Le note parlano alla cucina, non al cliente.
        #expect(!righe.contains { $0.contains("glutine") })
    }
}

/// Una stampante che ricorda cosa le è stato mandato.
private actor CartaDoppia: PrintDevice {
    nonisolated let id = HardwareDeviceID("carta-doppia")
    private(set) var fogli: [PrintDocument] = []
    func print(_ document: PrintDocument) async throws { fogli.append(document) }
    func status() async -> HardwareStatus { .ready }
}

/// Il gesto «porta il conto», guidato senza schermata né stampante.
@MainActor
@Suite("Stampa del preconto")
struct PrecontoModelTests {
    private struct Dispositivi: HardwareAdminData {
        var righe: [DeviceConfiguration]
        func active() async throws(AdminDataFailure) -> [DeviceConfiguration] { righe }
        func all() async throws(AdminDataFailure) -> [DeviceConfiguration] { righe }
        func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) {}
    }

    private static let stampante = DeviceConfiguration(
        id: UUID(), name: "Cassa", kind: "receipt_printer", driver: "epson_epos",
        host: "192.0.2.1", department: nil, active: true, printsBill: true)

    @Test("Senza una stampante per i preconti lo dice e non segna il tavolo")
    func withoutAPrinterTheTableIsNotMarked() async {
        let data = PreviewPrecontoData(bill: conto([riga("Acqua", prezzo: 250)]))
        let model = PrecontoModel(data: data, devices: Dispositivi(righe: []))
        #expect(await !model.stampa(orderID: tavolo, tavolo: "12"))
        #expect(model.esito?.contains("Hardware") == true)
        #expect(data.contiChiesti.isEmpty)
    }

    @Test("Se la carta non esce il tavolo non risulta «conto chiesto»")
    func aFailedPrintDoesNotMarkTheTable() async {
        let data = PreviewPrecontoData(bill: conto([riga("Acqua", prezzo: 250)]))
        // Un hub vuoto: la stampante c'è in configurazione ma non si registra.
        let model = PrecontoModel(data: data, devices: Dispositivi(righe: [Self.stampante]),
                                  registro: { _ in HardwareHub() })
        #expect(await !model.stampa(orderID: tavolo, tavolo: "12"))
        #expect(data.contiChiesti.isEmpty)
    }

    @Test("Stampato il foglio, il tavolo risulta «conto chiesto»")
    func aPrintedBillMarksTheTable() async throws {
        let data = PreviewPrecontoData(bill: conto([riga("Acqua", prezzo: 250)]))
        let carta = CartaDoppia()
        let hub = HardwareHub()
        try await hub.registerPrintDevice(carta, department: HardwareComposer.preconti)
        let model = PrecontoModel(data: data, devices: Dispositivi(righe: [Self.stampante]),
                                  registro: { _ in hub })
        #expect(await model.stampa(orderID: tavolo, tavolo: "12"))
        #expect(data.contiChiesti == [tavolo])
        #expect(await carta.fogli.count == 1)
    }

    @Test("Una stampante che fa solo i preconti entra nell'hub senza reparto")
    func aBillOnlyPrinterIsComposed() async {
        let esito = await HardwareComposer.build(from: [Self.stampante])
        #expect(esito.rejected.isEmpty)
        #expect(await esito.hub.hasDevice(role: .productionPrint))
    }
}

/// Dalla riga di configurazione al driver.
@Suite("Composizione di POS e cassetto")
struct ComposizioneCassaTests {
    private func riga(_ kind: String, _ driver: String, host: String = "192.0.2.9",
                      reparto: String? = nil, cassetto: Bool = false,
                      tid: String? = nil) -> DeviceConfiguration {
        DeviceConfiguration(id: UUID(), name: "Prova", kind: kind, driver: driver, host: host,
                            department: reparto, active: true, opensDrawer: cassetto, terminalId: tid)
    }

    @Test("Un POS senza codice terminale si rifiuta, e dice perché")
    func aTerminalWithoutItsCodeIsRejected() async {
        let esito = await HardwareComposer.build(from: [riga("payment_terminal", "ecr17")])
        #expect(esito.rejected.count == 1)
        #expect(await !esito.hub.hasDevice(role: .payment))
    }

    @Test("Un POS completo entra nell'hub")
    func aCompleteTerminalIsComposed() async {
        let esito = await HardwareComposer.build(from: [riga("payment_terminal", "ecr17", tid: "12345678")])
        #expect(esito.rejected.isEmpty)
        #expect(await esito.hub.hasDevice(role: .payment))
    }

    @Test("Il cassetto si offre solo se qualcuno lo comanda")
    func theDrawerIsOfferedOnlyWhenAssigned() async {
        let senza = await HardwareComposer.build(from: [riga("fiscal_register", "epson_fiscal")])
        #expect(await CheckoutHardware.from(senza).cassetto == nil)
        let con = await HardwareComposer.build(from: [riga("fiscal_register", "epson_fiscal", cassetto: true)])
        #expect(await CheckoutHardware.from(con).cassetto != nil)
    }

    @Test("Senza registratore il conto si chiude lo stesso")
    func withoutARegisterTheBillStillCloses() {
        #expect(CheckoutHardware.none.configurazione.allowsClosingWithoutReceipt)
        #expect(!CheckoutHardware.none.configurazione.hasFiscalDevice)
    }
}

@MainActor
@Suite("Prima nota")
struct PrimaNotaModelTests {
    private func modello(_ data: PreviewPrimaNotaData) -> PrimaNotaModel {
        PrimaNotaModel(data: data, workforce: PreviewWorkforceAdminData(),
                       // Vuoto di proposito: con i dispositivi d'esempio la prima
                       // nota interrogherebbe davvero la rete del locale.
                       devices: PreviewHardwareAdminData(devices: []))
    }

    @Test("Si apre con il fondo, si muove denaro, si conta e si chiude")
    func aWholeEvening() async throws {
        let model = modello(PreviewPrimaNotaData(aperta: nil))
        await model.carica()
        #expect(model.sessione == nil && model.caricata)

        #expect(await model.apri(fondoCents: 10_000))
        #expect(model.sessione?.floatCents == 10_000)

        #expect(await model.registra(.prelievo, cents: 3_000, motivo: " Fornitore "))
        #expect(model.movimenti.first?.reason == "Fornitore")

        #expect(await model.chiudi(CashCount(cashCents: 34_500, posCents: 48_000, fiscalCents: nil)))
        #expect(model.sessione == nil)
        let chiusa = try #require(model.chiuse.first)
        #expect(chiusa.cashDifferenceCents == -500)
        #expect(chiusa.posDifferenceCents == 0)
        #expect(chiusa.fiscalDifferenceCents == nil)
    }

    @Test("Un movimento senza motivo o senza importo non parte")
    func aMovementNeedsAReasonAndAnAmount() async {
        let model = modello(PreviewPrimaNotaData())
        await model.carica()
        #expect(await !model.registra(.versamento, cents: 1_000, motivo: "  "))
        #expect(await !model.registra(.versamento, cents: 0, motivo: "Spiccioli"))
        #expect(model.movimenti.isEmpty)
    }

    @Test("Un importo di serata supera il tetto dei prezzi")
    func anEveningTotalIsNotAPrice() {
        #expect(PrimaNotaModel.cents("4850,50") == 485_050)
        #expect(PrimaNotaModel.cents("abc") == nil)
    }

    @Test("Una carta da verificare si spiega, invece di «operazione non riuscita»")
    func aPendingCardIsExplained() {
        #expect(PrimaNotaModel.messaggio(.backend("55006")).contains("carta"))
        #expect(PrimaNotaModel.messaggio(.unavailable(nil)) == AdminDataFailure.unavailable(nil).displayMessage)
    }

    @Test("Una lettura fallita non dice che la cassa è chiusa")
    func aFailedReadIsNotAClosedRegister() async {
        let model = modello(PreviewPrimaNotaData(failure: .unavailable("timeout")))
        await model.carica()
        #expect(!model.caricata)
        #expect(model.avviso != nil)
    }
}

@MainActor
@Suite("Da regolarizzare")
struct DaRegolarizzareModelTests {
    private static let giorno = Date(timeIntervalSince1970: 1_766_358_000)

    private func documento(_ parti: [VATAmount], id: UUID = UUID()) -> EMCoreDomain.FiscalDocument {
        EMCoreDomain.FiscalDocument(id: id, kind: .emergenza, orderId: UUID(), parentDocumentId: nil,
                       docNumber: nil, docDate: Self.giorno,
                       totalCents: parti.reduce(0) { $0 + $1.grossCents },
                       transmissionStatus: .sconosciuto, transmissionDetail: nil,
                       createdAt: Self.giorno, vatBreakdown: parti)
    }

    @Test("I totali sommano per giornata e aliquota, con l'imponibile scorporato una volta")
    func totalsGroupByDayAndRate() {
        let totali = DaRegolarizzareModel.totali([
            documento([VATAmount(rate: 10, grossCents: 1_100), VATAmount(rate: 22, grossCents: 1_220)]),
            documento([VATAmount(rate: 10, grossCents: 2_200)]),
        ])
        #expect(totali.map(\.aliquota) == [10, 22])
        #expect(totali.map(\.lordoCents) == [3_300, 1_220])
        #expect(totali.map(\.imponibileCents) == [3_000, 1_000])
    }

    @Test("Regolarizzare vuole un riferimento e toglie la vendita dall'elenco")
    func regularizingNeedsAReference() async {
        let vendita = documento([VATAmount(rate: 10, grossCents: 1_100)])
        let model = DaRegolarizzareModel(data: PreviewRegolarizzazioneData(documenti: [vendita]))
        await model.carica()
        #expect(await !model.regolarizza(vendita, riferimento: "  "))
        #expect(model.quante == 1)
        #expect(await model.regolarizza(vendita, riferimento: "Prot. 42"))
        #expect(model.quante == 0)
    }
}

@MainActor
@Suite("Corrispettivi per aliquota")
struct AliquoteTests {
    @Test("Il CSV ha una riga per aliquota e i totali in fondo")
    func theCSVHasARowPerRate() async {
        let model = PeriodoReportModel(data: PreviewReportData())
        await model.carica()
        model.vista = .aliquote
        #expect(!model.vuoto)
        #expect(model.csv.nome.hasPrefix("aliquote-"))
        let righe = model.csv.testo.components(separatedBy: "\r\n")
        #expect(righe[0].contains("Imponibile;IVA"))
        #expect(righe.filter { $0.hasPrefix("Totale;") }.count == 2)
        #expect(righe.contains { $0.hasPrefix("Totale;10;2400,00;0,00;18,50;2381,50;2165,00;216,50") })
        #expect(ReportCSV.aliquota(5.5) == "5,5")
    }
}

@Suite("Conto al tavolo")
struct ContoAlTavoloTests {
    @Test("Con righe non inviate o in coda il conto non si chiude")
    func theBillWaitsForEveryLine() {
        let id = UUID()
        #expect(SalaHomeNavigation.puoChiudere(orderID: id, draftIsEmpty: true, inCoda: 0, invio: false))
        #expect(!SalaHomeNavigation.puoChiudere(orderID: id, draftIsEmpty: false, inCoda: 0, invio: false))
        #expect(!SalaHomeNavigation.puoChiudere(orderID: id, draftIsEmpty: true, inCoda: 1, invio: false))
        #expect(!SalaHomeNavigation.puoChiudere(orderID: nil, draftIsEmpty: true, inCoda: 0, invio: false))
    }
}

@MainActor
@Suite("Scheda di POS e stampante preconti")
struct SchedaDispositivoCassaTests {
    private func modello() -> DispositivoEditorModel {
        let model = DispositivoEditorModel(devices: PreviewHardwareAdminData(), dispositivo: nil)
        model.nome = "Prova"; model.host = "192.0.2.1"
        return model
    }

    @Test("Cambiando genere cambia il driver")
    func theDriverFollowsTheKind() {
        let model = modello()
        model.genere = "payment_terminal"
        #expect(model.driver == "ecr17")
        model.genere = "fiscal_register"
        #expect(model.driver == "epson_fiscal")
    }

    @Test("Il POS vuole il codice del terminale")
    func aTerminalNeedsItsCode() {
        let model = modello()
        model.genere = "payment_terminal"
        #expect(!model.valido)
        model.terminale = "12345678"
        #expect(model.valido)
        model.terminale = "ABC"
        #expect(!model.valido)
    }

    @Test("Una stampante di soli preconti fa a meno del reparto")
    func aBillPrinterNeedsNoDepartment() {
        let model = modello()
        #expect(!model.valido)
        model.stampaPreconti = true
        #expect(model.valido)
    }

    @Test("Il cassetto non si offre dove il driver lo rifiuta")
    func theDrawerIsNotOfferedOnRCH() {
        let model = modello()
        model.genere = "fiscal_register"
        #expect(model.puoAprireCassetto)
        model.driver = "rch_printf"
        #expect(!model.puoAprireCassetto)
    }
}
