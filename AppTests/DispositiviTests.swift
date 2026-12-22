import EMCheckout
import EMCoreDomain
import EMHardwareKit
import EMMoney
import Foundation
import Testing
@testable import EasyManager

/// Un servizio di pagamento che risponde quello che gli si dice, in ordine.
/// L'ultima risposta vale per tutte le successive.
private actor ServizioFinto: PagamentiOnlineData {
    private let avvio: Result<OnlinePayment, AdminDataFailure>
    private var letture: [Result<OnlinePayment, AdminDataFailure>]
    private let annullo: OnlinePayment?
    private(set) var annulli = 0

    init(avvio: Result<OnlinePayment, AdminDataFailure> = .success(.init(state: .inCorso)),
         letture: [Result<OnlinePayment, AdminDataFailure>] = [.success(.init(state: .inCorso))],
         annullo: OnlinePayment? = nil) {
        self.avvio = avvio
        self.letture = letture
        self.annullo = annullo
    }

    func avvia(dispositivo: UUID) async throws(AdminDataFailure) -> OnlinePayment { try avvio.get() }
    func ultimo(dispositivo: UUID) async throws(AdminDataFailure) -> OnlinePayment? {
        try (letture.count > 1 ? letture.removeFirst() : letture[0]).get()
    }
    func annulla(dispositivo: UUID) async throws(AdminDataFailure) -> OnlinePayment? {
        annulli += 1
        return annullo
    }
    func problema(dispositivo: UUID) async throws(AdminDataFailure) -> String? { nil }
    func lettori(fornitore: String) async throws(AdminDataFailure) -> [OnlineReader] {
        [OnlineReader(id: "rdr_1", name: "Solo cassa")]
    }
    func abbina(fornitore: String, codice: String, nome: String) async throws(AdminDataFailure) -> OnlineReader? {
        OnlineReader(id: "rdr_\(codice)", name: nome)
    }
}

/// Il silenzio non è un rifiuto, nemmeno quando il POS sta dietro internet.
@Suite("Pagamenti in rete")
struct PagamentoOnlineTests {
    private let importo = Money(cents: 1_000)

    private func pos(_ servizio: ServizioFinto, attesa: AttesaPagamento? = nil,
                     pazienza: Duration = .seconds(5)) -> PagamentoOnline {
        PagamentoOnline(dispositivo: UUID(), nome: "Solo", servizio: servizio, attesa: attesa,
                        intervallo: .milliseconds(1), pazienza: pazienza, pazienzaFinale: .milliseconds(30))
    }

    @Test("Si aspetta il cliente, e una lettura caduta non conta")
    func waitsForTheCustomer() async throws {
        let servizio = ServizioFinto(letture: [
            .success(.init(state: .inCorso)), .failure(.unavailable("rete")),
            .success(.init(state: .incerto)), .success(.init(state: .approvato, reference: "TX1")),
        ])
        #expect(try await pos(servizio).pay(importo) == .approved(reference: "TX1"))
        #expect(await servizio.annulli == 0)
    }

    @Test("Un rifiuto dice perché")
    func aRefusalSaysWhy() async throws {
        let servizio = ServizioFinto(letture: [.success(.init(state: .negato, detail: "Fondi insufficienti"))])
        #expect(try await pos(servizio).pay(importo) == .declined(reason: "Fondi insufficienti"))
    }

    @Test("Quello che non è mai partito si può ritentare")
    func whatNeverLeftThrows() async {
        for avvio: Result<OnlinePayment, AdminDataFailure> in [
            .success(.init(state: .nonInviato, detail: "lettore spento")), .failure(.unavailable("rete")),
        ] {
            await #expect(throws: HardwareIssue.self) { try await pos(ServizioFinto(avvio: avvio)).pay(importo) }
        }
    }

    @Test("Una risposta persa all'avvio è un dubbio")
    func aLostStartIsUncertain() async throws {
        let servizio = ServizioFinto(avvio: .failure(.mutationMayHaveCommitted("timeout")))
        guard case .uncertain = try await pos(servizio).pay(importo) else {
            Issue.record("doveva essere incerto"); return
        }
    }

    @Test("Finita la pazienza si annulla, e se nessuno risponde resta il dubbio")
    func patienceEnds() async throws {
        let muto = ServizioFinto()
        guard case .uncertain = try await pos(muto, pazienza: .milliseconds(5)).pay(importo) else {
            Issue.record("doveva essere incerto"); return
        }
        #expect(await muto.annulli == 1)

        let chiaro = ServizioFinto(annullo: .init(state: .annullato))
        #expect(try await pos(chiaro, pazienza: .milliseconds(5)).pay(importo) == .cancelled)
    }

    @MainActor
    @Test("Annullare mentre il cliente paga tiene il pagamento")
    func cancellingTooLateKeepsTheMoney() async throws {
        let attesa = AttesaPagamento()
        let servizio = ServizioFinto(
            avvio: .success(.init(state: .inCorso, qrText: "S6Y-PAY--1")),
            annullo: .init(state: .approvato, reference: "S1"))
        let pagamento = Task { try await pos(servizio, attesa: attesa).pay(importo) }
        while attesa.richiesta == nil { await Task.yield() }
        #expect(attesa.richiesta?.qr == "S6Y-PAY--1")
        attesa.annulla()

        #expect(try await pagamento.value == .approved(reference: "S1"))
        #expect(attesa.richiesta == nil)
    }

    @Test("La verifica porta l'ora del server, con cui la cassa riconosce il suo pagamento")
    func theInquiryCarriesTheServerTime() async throws {
        let ora = Date(timeIntervalSince1970: 1_000)
        let servizio = ServizioFinto(letture: [
            .success(.init(state: .approvato, reference: "TX1", startedAt: ora))])
        let ultimo = try await pos(servizio).lastPayment()
        #expect(ultimo?.outcome == .approved(reference: "TX1"))
        #expect(ultimo?.completedAt == ora)
    }
}

@Suite("Elenco dei modelli")
struct CatalogoModelliTests {
    private func riga(_ modello: ModelloDispositivo) -> DeviceConfiguration {
        DeviceConfiguration(
            id: UUID(), name: modello.nome, kind: modello.genere, driver: modello.driver, host: "192.0.2.1",
            department: modello.genere == "receipt_printer" ? "cucina" : nil, active: true,
            terminalId: "12345678", model: modello.id, connection: modello.connessione.rawValue)
    }

    @Test("Ogni modello proposto ha un driver che lo pilota")
    func everyModelIsComposed() async {
        for modello in CatalogoModelli.tutti {
            let esito = await HardwareComposer.build(
                from: [riga(modello)], online: .init(servizio: ServizioFinto()))
            #expect(esito.rejected.isEmpty, "\(modello.id)")
            #expect(await esito.hub.registeredDeviceIDs.count == 1, "\(modello.id)")
        }
    }

    @Test("Gli identificativi sono unici, e stanno nella colonna")
    func identifiersAreUnique() {
        #expect(Set(CatalogoModelli.tutti.map(\.id)).count == CatalogoModelli.tutti.count)
        #expect(CatalogoModelli.tutti.allSatisfy { (1...60).contains($0.id.count) })
        #expect(DispositivoEditorModel.generi.allSatisfy { !CatalogoModelli.modelli($0).isEmpty })
    }

    @Test("La ricerca trova per marca e per modello")
    func searchFindsBrandsAndModels() {
        #expect(SceltaModelloView.perMarca("receipt_printer", ricerca: "star").map(\.marca) == ["Star"])
        #expect(SceltaModelloView.perMarca("payment_terminal", ricerca: "A920").first?.marca == "PAX")
        #expect(SceltaModelloView.perMarca("fiscal_register", ricerca: "zzz").isEmpty)
        #expect(SceltaModelloView.perMarca("receipt_printer", ricerca: "zzz").count == 1)
    }

    @Test("POS e Satispay stanno nella stessa cassa")
    func severalTerminals() async {
        let righe = ["ecr17-pax", "satispay"].compactMap { CatalogoModelli.modello($0) }.map(riga)
        let esito = await HardwareComposer.build(from: righe, online: .init(servizio: ServizioFinto()))
        let cassa = await CheckoutHardware.from(esito)
        #expect(cassa.terminals.map(\.displayName) == righe.map(\.name))
        #expect(await cassa.terminals[1].terminalID == "online:\(righe[1].id.uuidString.lowercased())")
    }

    @Test("Con il solo Satispay la carta si segna ancora a mano")
    func satispayAloneKeepsManualCards() async throws {
        let righe = [CatalogoModelli.modello("satispay")].compactMap(\.self).map(riga)
        let cassa = await CheckoutHardware.from(
            HardwareComposer.build(from: righe, online: .init(servizio: ServizioFinto())))
        #expect(cassa.terminals.count == 2)
        #expect(cassa.terminals.first is CartaAMano)
    }

    @Test("Si scrive solo sulla porta che il servizio ha davvero")
    func theBluetoothPort() {
        #expect(ServiziStampante.porta(servizio: "18f0", caratteristiche: ["2AF1", "2AF0"])?.risposta == "2AF0")
        #expect(ServiziStampante.porta(servizio: "18F0", caratteristiche: ["2AF0"]) == nil)
        #expect(ServiziStampante.porta(servizio: "180A", caratteristiche: ["2A29"]) == nil)
    }
}

@MainActor
@Suite("Scheda dei dispositivi della 0.8")
struct SchedaDispositivi08Tests {
    private final class Archivio: HardwareAdminData, @unchecked Sendable {
        var salvati: [DeviceConfiguration] = []
        let online: (any PagamentiOnlineData)? = ServizioFinto()
        func active() async throws(AdminDataFailure) -> [DeviceConfiguration] { salvati }
        func all() async throws(AdminDataFailure) -> [DeviceConfiguration] { salvati }
        func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) { salvati.append(device) }
    }

    private func scheda(_ archivio: Archivio, _ modello: String) throws -> DispositivoEditorModel {
        let model = DispositivoEditorModel(devices: archivio, dispositivo: nil)
        model.scegli(try #require(CatalogoModelli.modello(modello)))
        model.nome = "Prova"
        return model
    }

    @Test("Una RT mai provata si accende solo dopo un sì")
    func anUntestedRegisterAsksFirst() async throws {
        let archivio = Archivio()
        let model = try scheda(archivio, "custom-rt")
        model.host = "192.0.2.1"; model.matricola = " 96mky1234567 "
        #expect(model.valido)

        await model.salva()
        #expect(model.chiedeConferma && archivio.salvati.isEmpty)

        await model.salva(confermata: true)
        #expect(archivio.salvati.first?.serialNumber == "96MKY1234567")
        #expect(archivio.salvati.first?.model == "custom-rt")
    }

    @Test("Una RT già in servizio si modifica senza richiedere")
    func anActiveRegisterDoesNotAskAgain() async {
        let archivio = Archivio()
        let model = DispositivoEditorModel(devices: archivio, dispositivo: DeviceConfiguration(
            id: UUID(), name: "RT", kind: "fiscal_register", driver: "epson_fiscal",
            host: "192.0.2.1", department: nil, active: true))
        await model.salva()
        #expect(archivio.salvati.count == 1)
    }

    @Test("Il modello porta con sé carta e collegamento")
    func theModelBringsPaperAndLink() async throws {
        let archivio = Archivio()
        let model = try scheda(archivio, "escpos-ble-58")
        #expect(!model.valido, "manca il nome Bluetooth")
        model.host = "MPT-II"; model.reparto = "bar"; model.senzaAccenti = true
        await model.salva()

        let salvato = try #require(archivio.salvati.first)
        #expect(salvato.connection == "bluetooth")
        #expect(salvato.paperColumns == 32)
        #expect(salvato.characterSet == "ascii")
    }

    @Test("Cambiando filo l'indirizzo di prima non resta")
    func changingLinkClearsTheAddress() throws {
        let model = try scheda(Archivio(), "escpos-80")
        model.host = "192.0.2.1"
        model.scegli(try #require(CatalogoModelli.modello("star-mcprint3")))
        #expect(model.host == "192.0.2.1")
        model.scegli(try #require(CatalogoModelli.modello("escpos-ble-80")))
        #expect(model.host.isEmpty)
    }

    @Test("Un lettore solo si sceglie da sé, Satispay non ne vuole")
    func readers() async throws {
        let archivio = Archivio()
        let sumup = try scheda(archivio, "sumup-solo")
        #expect(!sumup.valido)
        await sumup.cercaLettori()
        #expect(sumup.host == "rdr_1" && sumup.valido)
        sumup.codiceLettore = "ABCD"
        await sumup.abbinaLettore()
        #expect(sumup.host == "rdr_ABCD")

        let satispay = try scheda(archivio, "satispay")
        #expect(satispay.valido)
        await satispay.salva()
        #expect(archivio.salvati.last?.host == "satispay")
        #expect(archivio.salvati.last?.terminalId == nil)
    }

    @Test("Una riga di prima dell'elenco mostra ancora il suo modello")
    func oldRowsStillReadWell() {
        let vecchia = DeviceConfiguration(
            id: UUID(), name: "RT", kind: "fiscal_register", driver: "rch_printf",
            host: "192.0.2.1", department: nil, active: true)
        #expect(HardwareAdminModel.descrizione(vecchia).contains("RCH"))
    }
}
