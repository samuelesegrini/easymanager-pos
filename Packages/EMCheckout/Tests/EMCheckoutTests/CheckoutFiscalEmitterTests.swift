import Foundation
import Testing
import EMCheckoutTesting
import EMMoney
@testable import EMCheckout

/// Un issuer che stampa, o che si rifiuta di farlo.
private struct ScriptedIssuer: CheckoutFiscalIssuing {
    var failure: (any Error)?
    var number = "DOC-1"

    private func outcome() throws -> CheckoutFiscalIssuance {
        if let failure { throw failure }
        return CheckoutFiscalIssuance(
            documentNumber: number,
            transmission: .accepted,
            transmissionDetail: nil,
            rawResponse: nil
        )
    }

    func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance {
        try outcome()
    }
}

/// Un registro che rifiuta il timbro, la registrazione, o entrambi.
private actor RefusingRegistry: CheckoutPaymentDataStore {
    enum Refusal: Sendable { case stamp, record, none }
    private let refusal: Refusal
    private(set) var stamped = false
    private(set) var recorded = false

    init(refusing: Refusal) { self.refusal = refusing }

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] { [] }
    func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID { UUID() }

    func stampFiscalDocument(
        orderId: UUID, document: String
    ) async throws(CheckoutDataFailure) {
        if refusal == .stamp { throw .backend("registro-muto") }
        stamped = true
    }

    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) {}

    func recordFiscalDocument(
        _ record: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID {
        if refusal == .record { throw .backend("registro-muto") }
        recorded = true
        return UUID()
    }

    func fiscalDocuments(
        orderId: UUID
    ) async throws(CheckoutDataFailure) -> [FiscalDocument] { [] }
}

private func aRefund() -> CheckoutFiscalRefund {
    CheckoutFiscalRefund(
        lines: [
            try! CheckoutFiscalReceipt.Line(
                description: "Margherita", quantity: 1,
                unitPrice: Money(cents: 800), department: 2
            ),
        ],
        originalDocumentNumber: "DOC-0",
        originalDate: Date(timeIntervalSince1970: 0)
    )
}

/// L'emissione fiscale ha quattro passi e un modo preciso di fallire a metà:
/// dopo la stampa non si torna indietro. Il reso lo riscriveva a mano dentro una
/// vista, e ne sbagliava tre parti su quattro.
@Suite("Emissione fiscale")
struct CheckoutFiscalEmitterTests {
    @Test("Un reso battuto e registrato non chiede riconciliazione")
    func aFullyRecordedRefundNeedsNothing() async throws {
        let registry = RefusingRegistry(refusing: .none)
        let emitter = CheckoutFiscalEmitter(issuer: ScriptedIssuer(), registry: registry)

        let esito = try await emitter.refund(
            aRefund(), orderID: UUID(), parentDocumentID: UUID()
        )

        #expect(esito.kind == .reso)
        #expect(!esito.needsReconciliation)
        #expect(await registry.stamped, "l'ordine si timbra: la vista non lo faceva")
        #expect(await registry.recorded)
    }

    /// Il punto: la RT ha stampato. Un registro muto non annulla il documento,
    /// e presentarlo come errore direbbe al cassiere una cosa falsa.
    @Test("Un registro muto lascia un reso da riconciliare, non un errore")
    func aMuteRegistryLeavesSomethingToReconcile() async throws {
        let emitter = CheckoutFiscalEmitter(
            issuer: ScriptedIssuer(),
            registry: RefusingRegistry(refusing: .record)
        )

        let esito = try await emitter.refund(
            aRefund(), orderID: UUID(), parentDocumentID: UUID()
        )

        #expect(esito.needsReconciliation)
        #expect(esito.documentNumber == "DOC-1", "il documento è uscito e si sa quale")
        #expect(esito.registryFailureMessage != nil)
    }

    /// Timbro e registro sono due scritture indipendenti, e il registro è
    /// quella che fa esistere il documento davanti al fisco. Fermarsi al primo
    /// errore lasciava un reso stampato **fuori** dal registro.
    @Test("Un timbro rifiutato non impedisce la registrazione")
    func aRefusedStampStillRecordsTheDocument() async throws {
        let registry = RefusingRegistry(refusing: .stamp)
        let emitter = CheckoutFiscalEmitter(issuer: ScriptedIssuer(), registry: registry)

        let esito = try await emitter.refund(
            aRefund(), orderID: UUID(), parentDocumentID: UUID()
        )

        #expect(!esito.stampedOrder)
        #expect(await registry.recorded, "il documento entra comunque nel registro")
        #expect(esito.recordedDocumentId != nil)
        #expect(esito.needsReconciliation, "l'ordine resta da timbrare")
    }

    /// La stampa è l'unico passo che, fallendo, annulla l'operazione — ed è
    /// l'unico il cui errore si mostra al cassiere.
    @Test("Una RT che non risponde ferma tutto, e il dubbio si dice come dubbio")
    func aSilentPrinterLeavesADoubt() async {
        let emitter = CheckoutFiscalEmitter(
            issuer: ScriptedIssuer(failure: ScriptedFiscalFailure.paperOut),
            registry: RefusingRegistry(refusing: .none)
        )

        await #expect(throws: CheckoutFailure.fiscalOutcomeUnknown) {
            _ = try await emitter.refund(aRefund(), orderID: UUID(), parentDocumentID: nil)
        }
    }

    @Test("Una RT che dice di non aver stampato ferma tutto, con un messaggio leggibile")
    func aRefusingPrinterStopsEverything() async {
        let emitter = CheckoutFiscalEmitter(
            issuer: ScriptedIssuer(failure: CheckoutFiscalNotPrinted(message: "Carta finita")),
            registry: RefusingRegistry(refusing: .none)
        )

        do {
            _ = try await emitter.refund(aRefund(), orderID: UUID(), parentDocumentID: nil)
            Issue.record("una RT muta deve fermare il reso")
        } catch {
            guard case .hardware(let message) = error else {
                Issue.record("il guasto della RT si dice come guasto: \(error)")
                return
            }
            #expect(!message.contains("EMCheckout"), "niente nomi di tipi Swift a schermo")
        }
    }
}

private enum ScriptedFiscalFailure: Error {
    case paperOut
}
