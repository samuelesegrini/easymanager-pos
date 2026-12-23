import Testing
import Foundation
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMFiscalIT
import EMHardwareKit
@testable import EasyManager

/// I filtri temporali e i simboli della schermata Documenti, senza montare la view.
@Suite("Documenti fiscali")
struct DocumentiViewTests {
    /// Un istante fisso: un test sul tempo che chiama `Date()` fallisce a
    /// mezzanotte e passa tutto il resto del giorno.
    private var riferimento: Date {
        DateComponents(calendar: .current, timeZone: .current,
                       year: 2026, month: 8, day: 3, hour: 15).date!
    }

    @Test("Oggi è un giorno solo")
    func todayIsOneDay() {
        let (da, a) = DocumentiModel.intervallo(.oggi, from: riferimento)
        #expect(Calendar.current.isDate(da, inSameDayAs: riferimento))
        #expect(Calendar.current.isDate(a, inSameDayAs: riferimento))
    }

    @Test("L'ultima settimana copre sette giorni contando oggi")
    func lastWeekIsSevenDays() {
        let (da, a) = DocumentiModel.intervallo(.settimana, from: riferimento)
        #expect(Calendar.current.dateComponents([.day], from: da, to: a).day == 6)
    }

    @Test("L'ultimo mese arriva a trenta giorni indietro")
    func lastMonthIsThirtyDays() {
        let (da, a) = DocumentiModel.intervallo(.mese, from: riferimento)
        #expect(Calendar.current.dateComponents([.day], from: da, to: a).day == 29)
    }

    @Test("L'intervallo non guarda mai avanti")
    func neverLooksAhead() {
        for periodo in DocumentiModel.Periodo.allCases {
            let (da, a) = DocumentiModel.intervallo(periodo, from: riferimento)
            #expect(da <= a)
            #expect(a <= riferimento)
        }
    }

    /// L'asserzione e' la stessa di prima; e' cambiato dove vive la risposta.
    ///
    /// DocumentiView aveva un proprio `simbolo(_:)` e un proprio `colore(_:)`,
    /// cioe' una copia del vocabolario degli esiti che poteva divergere da
    /// quella vera senza che niente lo dicesse. Ora c'e' un posto solo, e il
    /// test interroga quello.
    @Test("Un errore di trasmissione si riconosce a colpo d'occhio")
    func failureIsLoud() {
        #expect(EMStatus(transmission: .errore).role == .urgenza)
        #expect(EMStatus(transmission: .ok).role == .quiete)
        // «Non lo so» non deve somigliare a «è andata bene»: tre simboli diversi.
        let simboli = TransmissionStatus.allCases.map { EMStatus(transmission: $0).symbol }
        #expect(Set(simboli).count == 3)
        // E nessuno dei tre e' muto: il lettore deve poterli annunciare.
        for stato in TransmissionStatus.allCases {
            #expect(!EMStatus(transmission: stato).label.isEmpty)
        }
    }
}

/// A quale chiusura si riferisce l'esito dell'ultimo invio.
///
/// La regola: un «ok» che non si può attribuire resta sconosciuto. Il difetto
/// della 0.9 era scriverlo sui documenti del giorno in cui si toccava il pulsante.
@Suite("Verifica invio")
struct VerificaInvioTests {
    private static func roma(_ giorno: Int, _ ora: Int, _ minuto: Int = 0) -> Date {
        DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "Europe/Rome"),
                       year: 2026, month: 12, day: giorno, hour: ora, minute: minuto).date!
    }

    private func chiusura(_ quando: Date, _ stato: TransmissionStatus = .sconosciuto) -> FiscalClosing {
        FiscalClosing(id: UUID(), closedAt: quando, transmissionStatus: stato)
    }

    private func esito(_ stato: FiscalTransmission, del giorno: Date?) -> FiscalOutcome {
        FiscalOutcome(documentNumber: "", transmission: stato, transmissionDetail: "esito", transmissionDate: giorno)
    }

    @Test("Chiuso alle 23:50 e verificato dopo mezzanotte: l'esito è di quella chiusura")
    func afterMidnight() {
        let sera = chiusura(Self.roma(20, 23, 50))
        for invio in [Self.roma(20, 0), Self.roma(21, 0)] {
            #expect(DocumentiModel.leggi(esito(.ok, del: invio), chiusura: sera, precedente: nil).stato == .ok)
        }
    }

    @Test("Se la RT non ha ancora trasmesso, l'esito di ieri non vale per oggi",
          arguments: [FiscalTransmission.ok, .errore])
    func previousTransmission(stato: FiscalTransmission) {
        let letto = DocumentiModel.leggi(
            esito(stato, del: Self.roma(19, 0)), chiusura: chiusura(Self.roma(20, 23, 50)),
            precedente: chiusura(Self.roma(19, 23, 50)))
        #expect(letto.stato == .sconosciuto)
        #expect(letto.dettaglio?.contains("non ha ancora trasmesso") == true)
    }

    @Test("Due chiusure nello stesso giorno: un ok non si attribuisce, un errore si segnala")
    func twoClosingsOnTheSameDay() {
        let notte = chiusura(Self.roma(20, 1)), sera = chiusura(Self.roma(20, 23, 50))
        #expect(DocumentiModel.leggi(esito(.ok, del: Self.roma(20, 0)), chiusura: sera, precedente: notte).stato
                == .sconosciuto)
        #expect(DocumentiModel.leggi(esito(.errore, del: Self.roma(20, 0)), chiusura: sera, precedente: notte).stato
                == .errore)
        #expect(DocumentiModel.leggi(esito(.ok, del: Self.roma(21, 0)), chiusura: sera, precedente: notte).stato
                == .ok)
    }

    @Test("Senza la data dell'invio un ok resta sconosciuto, un errore no")
    func noDate() {
        let sera = chiusura(Self.roma(20, 23))
        #expect(DocumentiModel.leggi(esito(.ok, del: nil), chiusura: sera, precedente: nil).stato == .sconosciuto)
        #expect(DocumentiModel.leggi(esito(.errore, del: nil), chiusura: sera, precedente: nil).stato == .errore)
    }

    private struct NessunDispositivo: HardwareAdminData {
        func active() async throws(AdminDataFailure) -> [DeviceConfiguration] { [] }
        func all() async throws(AdminDataFailure) -> [DeviceConfiguration] { [] }
        func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) {}
    }

    private struct RT: FiscalDevice {
        let esito: FiscalOutcome
        let id = HardwareDeviceID("rt")
        func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome { esito }
        func dailyClose() async throws {}
        func transmissionReport() async throws -> FiscalOutcome { esito }
        func status() async -> HardwareStatus { .ready }
    }

    @MainActor
    private func modello(_ registro: RegistroFinto, _ esito: FiscalOutcome) -> DocumentiModel {
        DocumentiModel(fiscalLedger: registro, devices: NessunDispositivo(), registro: { _ in
            let hub = HardwareHub()
            try? await hub.registerFiscalDevice(RT(esito: esito))
            return hub
        })
    }

    @Test("L'esito si scrive sull'ultima chiusura")
    @MainActor
    func writesOnTheLatestClosing() async {
        let sera = chiusura(Self.roma(20, 23, 50))
        let registro = RegistroFinto(chiusure: [sera, chiusura(Self.roma(19, 23))])
        await modello(registro, esito(.ok, del: Self.roma(20, 0))).verificaInvio()
        let esiti = await registro.esiti
        #expect(esiti.map(\.closingID) == [sera.id])
        #expect(esiti.map(\.status) == [.ok])
    }

    @Test("Prima di chiudere non si scrive niente, e una chiusura già inviata non si tocca")
    @MainActor
    func nothingToVerify() async {
        for chiusure in [[], [chiusura(Self.roma(20, 23), .ok)]] {
            let registro = RegistroFinto(chiusure: chiusure)
            let model = modello(registro, esito(.sconosciuto, del: nil))
            await model.verificaInvio()
            #expect(await registro.esiti.isEmpty)
            #expect(model.avviso != nil)
        }
    }
}
