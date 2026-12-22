import Foundation
import Testing
@testable import EMRCHPrintF
import EMFiscalIT
import EMHardwareKit
import EMMoney

private func riga(_ nome: String, _ quantita: Int, _ centesimi: Int, reparto: Int = 1) throws -> FiscalReceipt.Line {
    try FiscalReceipt.Line(description: nome, quantity: quantita,
                           unitPrice: Money(cents: centesimi), department: reparto)
}

/// Un trasporto finto che registra cosa si è mandato e risponde a copione.
private final class Registro: @unchecked Sendable {
    private let lock = NSLock()
    private var corpi: [String] = []
    private var risposte: [String]

    /// Risponde nell'ordine dato; l'ultima risposta vale per tutte le successive.
    init(risposta: String...) { risposte = risposta }

    var inviati: [String] { lock.withLock { corpi } }

    func trasporto() -> RCHFiscalDevice.Transport {
        { [self] url, corpo, _ in
            #expect(url.absoluteString == "http://10.0.0.3/service.cgi")
            return lock.withLock {
                corpi.append(corpo)
                return risposte.count > 1 ? risposte.removeFirst() : risposte[0]
            }
        }
    }
}

private let ok = "<Service><Request><errorCode>0</errorCode><busy>0</busy></Request></Service>"

@Suite("Comandi RCH")
struct RCHCommandsTests {
    @Test("Uno scontrino è azzeramento, righe, subtotale e pagamenti")
    func receiptCommands() throws {
        let scontrino = FiscalReceipt(
            lines: [try riga("Birra (rossa) 0,4/l", 2, 550, reparto: 2), try riga("Patatine", 1, 400)],
            payments: [.init(method: .elettronico, amount: Money(cents: 1500))])
        #expect(try RCHCommands.receipt(scontrino, profile: .rchPrintF) == [
            "=K",
            "=R2/$550/*2/(Birra rossa 0,4 l)",
            "=R1/$400/(Patatine)",
            "=S",
            "=T4/$1500",
        ])
    }

    @Test("Un pagamento che il profilo non prevede si rifiuta")
    func unknownPaymentIsRejected() throws {
        let buono = FiscalReceipt(lines: [try riga("Menù", 1, 1000)],
                                  payments: [.init(method: .buonoPasto, amount: Money(cents: 1000))])
        #expect(throws: HardwareIssue.self) { try RCHCommands.receipt(buono, profile: .rchPrintF) }
    }

    /// Meglio non stampare che stampare uno scontrino senza il dato richiesto.
    @Test("Un dato del cliente si rifiuta, invece di perderlo")
    func customerDataIsRejected() throws {
        let scontrino = FiscalReceipt(lines: [try riga("Menù", 1, 1000)],
                                      payments: [.init(method: .elettronico, amount: Money(cents: 1000))],
                                      customer: .lottery("AB12CD34"))
        #expect(throws: HardwareIssue.self) { try RCHCommands.receipt(scontrino, profile: .rchPrintF) }
    }

    @Test("Il saldo di un non riscosso si rifiuta")
    func settlementIsRejected() throws {
        let saldo = FiscalReceipt(lines: [try riga("Menù", 1, 1000)],
                                  payments: [.init(method: .contanti, amount: Money(cents: 1000))],
                                  reference: .init(documentNumber: "0042", date: Date()))
        #expect(throws: HardwareIssue.self) { try RCHCommands.receipt(saldo, profile: .rchPrintF) }
    }

    @Test("Le descrizioni perdono i separatori e si fermano a 32 caratteri")
    func descriptionsAreSanitised() {
        #expect(RCHCommands.description("a(b)c/d<e>&f\ng") == "a b c d e f g")
        #expect(RCHCommands.description("()") == "-")
        #expect(RCHCommands.description(String(repeating: "x", count: 40)).count == 32)
    }

    @Test("L'XML ha un cmd per comando, con l'escape")
    func xmlEnvelope() {
        #expect(RCHCommands.xml(["=K", "=R1/$1/(a)"])
                == "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Service><cmd>=K</cmd><cmd>=R1/$1/(a)</cmd></Service>")
        #expect(RCHCommands.dailyClose() == ["=C3", "=C10", "=C1"])
    }
}

@Suite("Driver RCH")
struct RCHFiscalDeviceTests {
    @Test("Lo scontrino parte a service.cgi e l'esito resta onesto sul numero")
    func receiptGoesToServiceCGI() async throws {
        let registro = Registro(risposta: ok)
        let rt = RCHFiscalDevice(host: "10.0.0.3", timeout: 1, profile: .rchPrintF,
                                 transport: registro.trasporto())
        let esito = try await rt.receipt(FiscalReceipt(
            lines: [try riga("Caffè", 1, 120)],
            payments: [.init(method: .contanti, amount: Money(cents: 200))]))
        #expect(registro.inviati.count { $0.contains("<cmd>=T1/$200</cmd>") } == 1)
        #expect(esito.documentNumber.isEmpty)
        #expect(esito.transmission == .sconosciuto)
        #expect(esito.rawResponse == ok)
    }

    @Test("Il numero si dà solo se il contatore avanza di uno", arguments: [
        ((27, 16), (27, 17), "0028-0017"), ((27, 16), (27, 16), ""), ((27, 16), (27, 18), ""), ((27, 16), (28, 1), ""),
    ])
    func documentNumber(prima: (Int, Int), dopo: (Int, Int), numero: String) async throws {
        func risposta(_ contatori: (Int, Int)) -> String {
            "<Service><Request><errorCode>0</errorCode><busy>0</busy><lastZ>\(contatori.0)</lastZ>"
                + "<lastDocF>\(contatori.1)</lastDocF></Request></Service>"
        }
        let rt = RCHFiscalDevice(host: "10.0.0.3", timeout: 1, profile: .rchPrintF,
                                 transport: Registro(risposta: risposta(prima), risposta(dopo)).trasporto())
        let esito = try await rt.receipt(FiscalReceipt(
            lines: [try riga("Caffè", 1, 120)], payments: [.init(method: .contanti, amount: Money(cents: 120))]))
        #expect(esito.documentNumber == numero)
    }

    @Test("La chiusura manda modo Z, funzione 10 e ritorno in registrazione")
    func dailyCloseSequence() async throws {
        let registro = Registro(risposta: ok)
        let rt = RCHFiscalDevice(host: "10.0.0.3", timeout: 1, profile: .rchPrintF,
                                 transport: registro.trasporto())
        try await rt.dailyClose()
        #expect(registro.inviati == [RCHCommands.xml(["=C3", "=C10", "=C1"])])
    }

    @Test("Rapporto X e reso non sono dichiarati e si rifiutano")
    func unsupportedOperationsAreRefused() async throws {
        let rt = RCHFiscalDevice(host: "10.0.0.3", timeout: 1, profile: .rchPrintF,
                                 transport: Registro(risposta: ok).trasporto())
        #expect(!rt.capabilities.contains(.fiscalInterimReport))
        #expect(!rt.capabilities.contains(.fiscalRefund))
        await #expect(throws: HardwareIssue.self) { try await rt.interimReport() }
    }

    @Test("errorCode diverso da 0, busy e risposte illeggibili diventano HardwareIssue")
    func responsesAreChecked() throws {
        #expect(throws: Never.self) { try RCHFiscalDevice.check(ok) }
        #expect(throws: HardwareIssue.rejected(code: "rch-20", message: "la RT RCH ha risposto errore 20")) {
            try RCHFiscalDevice.check("<Service><errorCode>20</errorCode></Service>")
        }
        #expect(throws: HardwareIssue.busy) {
            try RCHFiscalDevice.check("<Service><errorCode>0</errorCode><busy>1</busy></Service>")
        }
        #expect(throws: HardwareIssue.self) { try RCHFiscalDevice.check("<html/>") }
    }

    @Test("Una RT che non risponde è irraggiungibile")
    func unreachable() async throws {
        let rt = RCHFiscalDevice(host: "10.0.0.3", timeout: 1, profile: .rchPrintF,
                                 transport: { _, _, _ in throw URLError(.timedOut) })
        await #expect(throws: HardwareIssue.notReachable(endpoint: "10.0.0.3")) { try await rt.dailyClose() }
        if case .unavailable = await rt.status() {} else { Issue.record("una RT muta non è pronta") }
    }

    @Test("Il driver entra nell'hub e la chiusura passa dalla corsia fiscale")
    func hubRoutesDailyClose() async throws {
        let registro = Registro(risposta: ok)
        let hub = HardwareHub()
        try await hub.registerFiscalDevice(RCHFiscalDevice(host: "10.0.0.3", timeout: 1, profile: .rchPrintF,
                                                           transport: registro.trasporto()))
        try await hub.dailyClose()
        #expect(registro.inviati.count == 1)
    }
}
