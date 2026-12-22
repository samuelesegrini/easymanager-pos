import Foundation
import Testing
import EMCheckout
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMFiscalIT
import EMHardwareKit
import EMOrderTaking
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
    /// Un reso di prima della 0.9: si sa quanto, non cosa.
    var resoSenzaVoci: Int?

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
    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [EMCheckout.FiscalDocument] {
        registrati.map { documento(di: $0.parentDocumentID, totale: $0.total.cents, voci: $0.refundedItems) }
            + (resoSenzaVoci.map { [documento(di: originale, totale: $0, voci: nil)] } ?? [])
    }
    var originale: UUID?

    private func documento(
        di padre: UUID?, totale: Int, voci: [CheckoutRefundedItem]?
    ) -> EMCheckout.FiscalDocument {
        EMCheckout.FiscalDocument(
            id: UUID(), kind: .reso, orderId: nil, parentDocumentId: padre, docNumber: "1",
            docDate: Date(timeIntervalSince1970: 0), totalCents: totale, transmissionStatus: .ok,
            transmissionDetail: nil, createdAt: Date(timeIntervalSince1970: 0), refundedItems: voci
        )
    }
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

private struct ContoDoppio: CheckoutOrderDataStore {
    var righe: [EMOrderTaking.OrderLine] = []
    var sconto = 0
    var coperti = 0

    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        CheckoutBillData(
            order: EMOrderTaking.Order(
                id: orderID, tableId: nil, channel: .sala, covers: coperti, coverChargeCents: 200,
                status: .chiuso, openedAt: Date(timeIntervalSince1970: 0), discountCents: sconto
            ),
            lines: righe
        )
    }
}

private func riga(
    _ nome: String, prezzo: Int, quantita: Int, id: UUID = UUID()
) -> EMOrderTaking.OrderLine {
    EMOrderTaking.OrderLine(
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
        righe: [EMOrderTaking.OrderLine] = [],
        sconto: Int = 0,
        coperti: Int = 0,
        documento doc: EMCoreDomain.FiscalDocument = documento(),
        dispositivi: DispositiviDoppio = DispositiviDoppio(),
        registro: RegistroDoppio = RegistroDoppio(),
        rt: RTDoppia = RTDoppia()
    ) -> ResoModel {
        ResoModel(
            registry: registro, devices: dispositivi,
            bills: ContoDoppio(righe: righe, sconto: sconto, coperti: coperti), documento: doc,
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

    @Test("Si rende quello che è stato pagato: sconto tolto, coperto compreso")
    func theDiscountIsNotGivenBack() async {
        let linea = UUID()
        let rt = RTDoppia()
        let model = modello(
            righe: [riga("Diavola", prezzo: 1_000, quantita: 2, id: linea)],
            sconto: 400, coperti: 2, rt: rt
        )
        await model.carica()

        #expect(model.righe.map(\.paid.cents) == [1_667, 333])
        for riga in model.righe { model.quantita[riga.id] = riga.refundable }
        await model.emetti()

        #expect(rt.resi.first?.total.cents == 2_000)
    }

    @Test("Quello che è già tornato indietro non si rende di nuovo, da nessuna cassa")
    func whatWentBackCannotGoBackAgain() async {
        let linea = UUID()
        let rt = RTDoppia()
        let registro = RegistroDoppio()
        let doc = documento()
        let righe = [riga("Margherita", prezzo: 1_000, quantita: 2, id: linea)]
        let prima = modello(righe: righe, documento: doc, registro: registro, rt: rt)
        let seconda = modello(righe: righe, documento: doc, registro: registro, rt: rt)
        await prima.carica()
        await seconda.carica()
        prima.quantita[linea] = 1
        seconda.quantita[linea] = 2

        await prima.emetti()
        await seconda.emetti()

        #expect(rt.resi.count == 1)
        #expect(!seconda.fatto)
        #expect(seconda.avviso?.contains("già reso") == true)
        #expect(seconda.righe.first?.refundable == 1)
    }

    @Test("Un reso senza voci limita comunque il totale")
    func anOldRefundStillLimitsTheTotal() async {
        let linea = UUID()
        let rt = RTDoppia()
        let registro = RegistroDoppio()
        let doc = documento()
        registro.originale = doc.id
        registro.resoSenzaVoci = 1_500
        let model = modello(
            righe: [riga("Margherita", prezzo: 1_000, quantita: 2, id: linea)],
            documento: doc, registro: registro, rt: rt
        )
        await model.carica()
        model.quantita[linea] = 1

        await model.emetti()

        #expect(rt.resi.isEmpty)
        #expect(model.avviso?.contains(EMMoneyFormat.testo(cents: 500)) == true)
    }

    @Test("Se la risposta si perde non si ribatte: si registra il numero stampato")
    func aLostAnswerIsNotPrintedTwice() async {
        let linea = UUID()
        let rt = RTDoppia()
        rt.guasto = URLError(.timedOut)
        let registro = RegistroDoppio()
        let model = modello(
            righe: [riga("Margherita", prezzo: 1_000, quantita: 2, id: linea)],
            registro: registro, rt: rt
        )
        await model.carica()
        model.quantita[linea] = 1

        await model.emetti()
        #expect(model.esitoIncerto)
        await model.emetti()
        #expect(rt.resi.count == 1)

        await model.registraStampato(numero: " 0001-0043 ")
        #expect(model.fatto)
        #expect(!model.esitoIncerto)
        #expect(registro.registrati.map(\.docNumber) == ["0001-0043"])
        #expect(registro.registrati.first?.refundedItems == [CheckoutRefundedItem(id: linea, quantity: 1)])
    }
}
