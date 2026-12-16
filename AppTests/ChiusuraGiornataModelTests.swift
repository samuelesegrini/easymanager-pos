import Foundation
import Testing
import EMCoreDomain
import EMFiscalIT
import EMHardwareKit
@testable import EasyManager

/// Una RT finta che conta chiusure e rapporti X, e può rifiutarli.
private actor RTFinta: FiscalDevice {
    nonisolated let id = HardwareDeviceID("rt-finta")
    nonisolated let sapeX: Bool
    private let rifiuto: HardwareIssue?
    private(set) var chiusure = 0
    private(set) var rapportiX = 0

    init(sapeX: Bool = true, rifiuto: HardwareIssue? = nil) {
        self.sapeX = sapeX
        self.rifiuto = rifiuto
    }

    nonisolated var capabilities: Set<HardwareCapability> {
        sapeX ? [.fiscalSale, .fiscalDailyClose, .fiscalInterimReport] : [.fiscalSale, .fiscalDailyClose]
    }

    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        FiscalOutcome(documentNumber: "1")
    }

    func dailyClose() async throws {
        if let rifiuto { throw rifiuto }
        chiusure += 1
    }

    func interimReport() async throws {
        guard sapeX else {
            throw HardwareIssue.rejected(code: "no-x-report", message: "niente rapporto X")
        }
        if let rifiuto { throw rifiuto }
        rapportiX += 1
    }

    nonisolated func status() async -> HardwareStatus { .ready }
}

private struct DispositiviFinti: HardwareAdminData {
    func active() async throws(AdminDataFailure) -> [DeviceConfiguration] { [] }
    func all() async throws(AdminDataFailure) -> [DeviceConfiguration] { [] }
    func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) {}
}

@MainActor
private func modello(con rt: RTFinta?) -> ChiusuraGiornataModel {
    ChiusuraGiornataModel(
        devices: DispositiviFinti(),
        registro: { _ in
            let hub = HardwareHub()
            if let rt { try? await hub.registerFiscalDevice(rt) }
            return hub
        },
        adesso: { Date(timeIntervalSince1970: 1_786_000_000) }
    )
}

@MainActor
@Suite("Chiusura giornata")
struct ChiusuraGiornataModelTests {
    @Test("La chiusura passa dalla RT e dice di verificare l'invio dopo")
    func dailyCloseRunsOnTheRegister() async {
        let rt = RTFinta()
        let model = modello(con: rt)
        await model.carica()
        #expect(model.puoChiudere)

        await model.chiusura()

        #expect(await rt.chiusure == 1)
        #expect(model.errore == nil)
        #expect(model.messaggio?.contains("Verifica invio") == true)
        #expect(model.ultimaChiusura == Date(timeIntervalSince1970: 1_786_000_000))
    }

    @Test("Il rapporto X non chiude la giornata")
    func interimReportDoesNotClose() async {
        let rt = RTFinta()
        let model = modello(con: rt)
        await model.carica()

        await model.rapportoX()

        #expect(await rt.rapportiX == 1)
        #expect(await rt.chiusure == 0)
        #expect(model.ultimaChiusura == nil)
    }

    @Test("Una RT senza rapporto X non offre il pulsante")
    func registerWithoutXReport() async {
        let model = modello(con: RTFinta(sapeX: false))
        await model.carica()
        #expect(model.puoChiudere)
        #expect(!model.puoStampareX)
    }

    @Test("Senza registratore non si chiude niente e si dice perché")
    func noRegister() async {
        let model = modello(con: nil)
        await model.carica()
        #expect(!model.puoChiudere)

        await model.chiusura()

        #expect(model.errore?.contains("Nessun registratore") == true)
        #expect(model.messaggio == nil)
    }

    @Test("Un rifiuto della RT arriva all'operatore e la chiusura non risulta fatta")
    func refusalIsShown() async {
        let rt = RTFinta(rifiuto: .paperOut)
        let model = modello(con: rt)
        await model.carica()

        await model.chiusura()

        #expect(await rt.chiusure == 0)
        #expect(model.errore != nil)
        #expect(model.messaggio == nil)
        #expect(model.ultimaChiusura == nil)
    }
}
