import Foundation
import Testing
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMEpsonEPOS

@Suite("Profilo FP e rapporto X")
struct EpsonProfileTests {
    @Test("Il profilo FP conosce tutti i mezzi di pagamento")
    func epsonProfileCoversEveryPaymentMethod() {
        // È la condizione che rende sicuro il `try!` delle varianti con
        // `operatorID`: se un mezzo nuovo entra in PaymentMethod, questo test
        // cade prima della cassa.
        for metodo in PaymentMethod.allCases {
            #expect(FiscalDeviceProfile.epsonFP.paymentCode(for: metodo) != nil, "manca \(metodo)")
        }
    }

    @Test("I codici escono dal profilo, non dal driver")
    func paymentCodesComeFromTheProfile() throws {
        var taratura = FiscalDeviceProfile.epsonFP
        taratura.paymentCodes[.elettronico] = .init(type: 2, index: 3, label: "Carta")
        let carta = FiscalReceipt(lines: sampleReceipt().lines,
                                  payments: [.init(method: .elettronico, amount: Money(cents: 1720))])
        let xml = try FiscalXML.receipt(carta, profile: taratura)
        #expect(xml.contains("index=\"3\""))
        #expect(xml.contains("description=\"Carta\""))
    }

    @Test("Un pagamento fuori profilo non si batte")
    func unknownPaymentIsRejected() {
        var ridotto = FiscalDeviceProfile.epsonFP
        ridotto.paymentCodes[.buonoPasto] = nil
        let buoni = FiscalReceipt(lines: sampleReceipt().lines,
                                  payments: [.init(method: .buonoPasto, amount: Money(cents: 1720))])
        #expect(throws: HardwareIssue.self) { try FiscalXML.receipt(buoni, profile: ridotto) }
    }

    @Test("Il richiamo del reso usa il testo del profilo")
    func refundReferenceUsesTheProfile() throws {
        var profilo = FiscalDeviceProfile.epsonFP
        profilo.refundReference = "RESO {numero} {data}"
        let reso = FiscalRefund(lines: sampleReceipt().lines, originalDocumentNumber: "0042",
                                originalDate: Date(timeIntervalSince1970: 1_785_542_400))
        #expect(try FiscalXML.refund(reso, profile: profilo).contains("message=\"RESO 0042 01/08/2026\""))
    }

    @Test("Il rapporto X è un printXReport, la chiusura un printZReport")
    func interimAndDailyReports() {
        #expect(FiscalXML.xReport().contains("<printXReport operator=\"1\" />"))
        #expect(FiscalXML.zReport().contains("<printZReport operator=\"1\" />"))
        #expect(EpsonFiscalDevice(host: "10.0.0.1").capabilities.contains(.fiscalInterimReport))
    }
}
