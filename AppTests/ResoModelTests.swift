import Foundation
import Testing
import EMCheckout
import EMCore
import EMCoreDomain
import EMFiscalIT
import EMHardwareKit
@testable import EasyManager

/// Una RT che risponde come le si dice, e ricorda cosa le è stato chiesto di battere.
private final class RTDoppia: CheckoutFiscalIssuing, @unchecked Sendable {
    var esito = CheckoutFiscalIssuance(documentNumber: "0001-0042", transmission: .accepted)
    var guasto: Error?
    private(set) var resi: [CheckoutFiscalRefund] = []

    func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance {
        if case .refund(let refund) = document { resi.append(refund) }
        if let guasto { throw guasto }
        return esito
    }
}

/// Il registro dei documenti, in memoria.
private final class RegistroDoppio: CheckoutPaymentDataStore, @unchecked Sendable {
    var storeCapabilities: CheckoutStoreCapabilities { CheckoutStoreCapabilities() }
    private(set) var registrati: [CheckoutFiscalRecord] = []

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [EMCheckout.Payment] { [] }
    func recordPayment(_ payment: CheckoutPaymentIntake) async throws(CheckoutDataFailure) -> UUID {
        UUID()
    }
    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure) {}
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) {}
    func recordFiscalDocument(
        _ document: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID {
        registrati.append(document)
        return UUID()
    }
    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [EMCheckout.FiscalDocument] { [] }
}

private struct DispositiviDoppio: HardwareAdminData {
    var attivi: [DeviceConfiguration] = [.previewList[0]]
    var failure: AdminDataFailure?

    func active() async throws(AdminDataFailure) -> [DeviceConfiguration] {
        if let failure { throw failure }
        return attivi
    }
    func all() async throws(AdminDataFailure) -> [DeviceConfiguration] { try await active() }
    func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) {}
}

private struct ContoDoppio: RegisterData {
    var righe: [OrderLine] = []
    func todayRevenueCents() async throws(AdminDataFailure) -> Int { 0 }
    func lines(orderID: UUID) async throws(AdminDataFailure) -> [OrderLine] { righe }
    func cancelOrder(_ orderID: UUID) async throws(AdminDataFailure) {}
    func voidLine(_ lineID: UUID, quantity: Int, reason: String) async throws(AdminDataFailure) {}
    func moveOrder(
        _ orderID: UUID, toTable tableID: UUID, merging: Bool
    ) async throws(AdminDataFailure) -> UUID { orderID }
    func fireCourse(orderID: UUID, course: Int) async throws(AdminDataFailure) -> [OrderLine] { [] }
    func suspendedOrders(customerID: UUID) async throws(AdminDataFailure) -> [Order] { [] }
}

private func riga(
    _ nome: String, prezzo: Int, quantita: Int, id: UUID = UUID()
) -> OrderLine {
    OrderLine(
        id: id, orderId: UUID(), menuItemId: UUID(), itemName: nome,
        unitPriceCents: prezzo, department: "1", vatRate: 10, quantity: quantita,
        variants: [], note: nil, course: 1, status: .servita,
        createdAt: Date(timeIntervalSince1970: 0)
    )
}

private func documento(
    orderID: UUID? = UUID(), numero: String? = "0001-0007"
) -> EMCoreDomain.FiscalDocument {
    EMCoreDomain.FiscalDocument(
        id: UUID(), kind: .scontrino, orderId: orderID, parentDocumentId: nil,
        docNumber: numero, docDate: Date(timeIntervalSince1970: 1_000_000),
        totalCents: 2_000, transmissionStatus: .ok,
        transmissionDetail: nil, createdAt: Date(timeIntervalSince1970: 1_000_000)
    )
}

/// Il reso, guidato senza RT, senza registro e senza schermata.
///
/// Sono le decisioni che muovono denaro davanti al fisco — quali righe tornano
/// indietro, cosa si batte, cosa si dice quando il registro non risponde — e
/// prima l'unico modo di eseguirle era disegnare `ResoView`.
@MainActor
@Suite("Reso")
struct ResoModelTests {
    private func modello(
        righe: [OrderLine] = [],
        documento doc: EMCoreDomain.FiscalDocument = documento(),
        dispositivi: DispositiviDoppio = DispositiviDoppio(),
        registro: RegistroDoppio = RegistroDoppio(),
        rt: RTDoppia = RTDoppia()
    ) -> ResoModel {
        ResoModel(
            registry: registro, devices: dispositivi,
            register: ContoDoppio(righe: righe), documento: doc,
            staffID: nil, issuer: { _ in rt }
        )
    }

    @Test("Un documento senza ordine si rende a mano, e lo dice")
    func documentWithoutOrderIsRefusedUpFront() async {
        let model = modello(documento: documento(orderID: nil))

        await model.carica()

        #expect(model.righe.isEmpty)
        #expect(model.avviso?.contains("a mano") == true)
    }

    @Test("Il totale conta solo le quantità spuntate")
    func totalCountsOnlyTheCheckedQuantities() async {
        let primo = UUID(), secondo = UUID()
        let model = modello(righe: [
            riga("Margherita", prezzo: 800, quantita: 2, id: primo),
            riga("Birra", prezzo: 500, quantita: 1, id: secondo)
        ])
        await model.carica()

        #expect(model.totale.cents == 0)
        #expect(!model.puoEmettere)

        model.quantita[primo] = 2
        #expect(model.totale.cents == 1_600)
        #expect(model.puoEmettere)
    }

    @Test("Senza righe spuntate non si batte niente")
    func nothingIsPrintedWithoutCheckedLines() async {
        let rt = RTDoppia()
        let model = modello(righe: [riga("Margherita", prezzo: 800, quantita: 1)], rt: rt)
        await model.carica()

        await model.emetti()

        #expect(rt.resi.isEmpty)
        #expect(!model.fatto)
        #expect(model.avviso == nil)
    }

    @Test("Il reso porta in RT solo le righe spuntate, e richiama l'originale")
    func refundCarriesOnlyTheCheckedLines() async {
        let primo = UUID(), secondo = UUID()
        let rt = RTDoppia()
        let doc = documento(numero: "0001-0007")
        let model = modello(
            righe: [
                riga("Margherita", prezzo: 800, quantita: 2, id: primo),
                riga("Birra", prezzo: 500, quantita: 1, id: secondo)
            ],
            documento: doc, rt: rt
        )
        await model.carica()
        model.quantita[primo] = 1

        await model.emetti()

        #expect(rt.resi.count == 1)
        #expect(rt.resi.first?.lines.count == 1)
        #expect(rt.resi.first?.lines.first?.description == "Margherita")
        #expect(rt.resi.first?.originalDocumentNumber == "0001-0007")
        #expect(rt.resi.first?.originalDate == doc.docDate)
        #expect(model.fatto)
        #expect(model.avviso == nil)
    }

    @Test("Il reso battuto finisce nel registro")
    func theRefundReachesTheLedger() async {
        let linea = UUID()
        let registro = RegistroDoppio()
        let model = modello(
            righe: [riga("Margherita", prezzo: 800, quantita: 1, id: linea)],
            registro: registro
        )
        await model.carica()
        model.quantita[linea] = 1

        await model.emetti()

        #expect(registro.registrati.count == 1)
        #expect(registro.registrati.first?.kind == .reso)
        #expect(registro.registrati.first?.docNumber == "0001-0042")
    }

    @Test("Senza registratore configurato il reso non parte")
    func withoutAFiscalDeviceTheRefundDoesNotStart() async {
        let linea = UUID()
        let rt = RTDoppia()
        let model = modello(
            righe: [riga("Margherita", prezzo: 800, quantita: 1, id: linea)],
            dispositivi: DispositiviDoppio(attivi: []), rt: rt
        )
        await model.carica()
        model.quantita[linea] = 1

        await model.emetti()

        #expect(rt.resi.isEmpty)
        #expect(!model.fatto)
        #expect(model.avviso?.contains("Hardware") == true)
    }

    @Test("Se la RT non stampa, il reso non risulta fatto")
    func aRefusedPrintLeavesTheRefundUndone() async {
        let linea = UUID()
        let rt = RTDoppia()
        rt.guasto = HardwareIssue.paperOut
        let model = modello(
            righe: [riga("Margherita", prezzo: 800, quantita: 1, id: linea)], rt: rt
        )
        await model.carica()
        model.quantita[linea] = 1

        await model.emetti()

        #expect(!model.fatto)
        #expect(model.avviso != nil)
        #expect(!model.inCorso)
    }
}
