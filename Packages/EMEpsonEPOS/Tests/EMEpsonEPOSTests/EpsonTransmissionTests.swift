import Foundation
import Testing
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMEpsonEPOS

/// L'esito dell'invio telematico all'Agenzia delle Entrate, letto dalla RT.
///
/// La regola che tiene insieme tutto: quello che non si riconosce resta
/// `sconosciuto`, mai `ok`. Un badge «?» manda qualcuno a controllare, un falso
/// «è andata bene» lascia scoprire il problema settimane dopo.
@Suite("Esito trasmissione")
struct EpsonTransmissionTests {
    @Test("Una trasmissione riuscita si legge come ok")
    func readsSuccess() async throws {
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><lastTransmissionOutcome>0</lastTransmissionOutcome>
        <lastTransmissionDate>02/08/2026</lastTransmissionDate></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        let esito = try await rt.transmissionReport()
        #expect(esito.transmission == .ok)
        #expect(esito.rawResponse?.contains("lastTransmissionOutcome") == true)
    }

    @Test("Un codice diverso da zero è un errore, e il dettaglio si conserva")
    func readsFailure() async throws {
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><lastTransmissionOutcome>2</lastTransmissionOutcome>
        <lastTransmissionDate>02/08/2026</lastTransmissionDate></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        let esito = try await rt.transmissionReport()
        #expect(esito.transmission == .errore)
        #expect(esito.transmissionDetail?.contains("2") == true)
        #expect(esito.transmissionDetail?.contains("02/08/2026") == true)
    }

    @Test("Una risposta che non parla di trasmissione resta sconosciuta, mai ok")
    func unknownIsNeverOK() async throws {
        // È la regola che rende innocuo l'aver dedotto i nomi degli elementi dal
        // manuale invece che da una FP vera: se non corrispondono si vede un
        // «?» e si va a guardare, invece di credere a un ok che nessuno ha detto.
        let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        #expect(try await rt.transmissionReport().transmission == .sconosciuto)
    }

    @Test("Un esito non numerico resta sconosciuto, e il grezzo si conserva")
    func nonNumericOutcomeIsUnknown() async throws {
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><lastTransmissionOutcome>BOH</lastTransmissionOutcome></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        let esito = try await rt.transmissionReport()
        #expect(esito.transmission == .sconosciuto)
        #expect(esito.transmissionDetail == "BOH")
    }

    @Test("La data dell'invio si legge nel fuso del locale, e una forma ignota resta nil",
          arguments: [("02/08/2026", true), ("02/08/2026 23:58", true), ("2026-08-02", false),
                      ("31/02/2026", false), ("0208202600", false), ("", false)])
    func readsTheDate(testo: String, valida: Bool) {
        let atteso = DateComponents(
            calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "Europe/Rome"),
            year: 2026, month: 8, day: 2).date
        let letta = EpsonFiscalDevice.transmissionDate(
            from: "<lastTransmissionDate>\(testo)</lastTransmissionDate>")
        #expect(letta == (valida ? atteso : nil))
    }

    @Test("Una RT che rifiuta la domanda solleva, non risponde 'ok'")
    func deviceRefusalThrows() async throws {
        let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_COVER_OPEN" status="4"/>"#)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        await #expect(throws: HardwareIssue.coverOpen) { _ = try await rt.transmissionReport() }
    }

    @Test("Un driver che non sa rispondere non inventa: sconosciuto")
    func defaultImplementationIsHonest() async throws {
        struct MutoRT: FiscalDevice {
            func receipt(_ r: FiscalReceipt) async throws -> FiscalOutcome {
                FiscalOutcome(documentNumber: "1")
            }
            func dailyClose() async throws {}
            // `checkHealth()` non esiste più: al suo posto c'è `status()`, che è
            // un requisito del protocollo e quindi si dispatcha davvero.
            let id = HardwareDeviceID("muto")
            func status() async -> HardwareStatus { .ready }
        }
        #expect(try await MutoRT().transmissionReport().transmission == .sconosciuto)
    }

    @Test("Lo scontrino continua a tornare col suo numero")
    func receiptStillReadsItsNumber() async throws {
        // `FiscalOutcome` ha guadagnato tre campi: quelli con default non devono
        // aver cambiato niente per chi batte uno scontrino normale.
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><fiscalReceiptNumber>0042</fiscalReceiptNumber></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        let esito = try await rt.receipt(sampleReceipt())
        #expect(esito.documentNumber == "0042")
        #expect(esito.transmission == .sconosciuto)
    }
}
