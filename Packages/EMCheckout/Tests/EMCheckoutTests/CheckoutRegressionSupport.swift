import Foundation
import EMCoreDomain
import EMHardwareKit
import EMHardwareKitTesting
import EMFiscalITTesting
import EMFiscalIT
import EMMoney
@testable import EMCheckout

/// Uno store di cassa che **sospende davvero** su ogni scrittura.
///
/// I doppi istantanei nascondono le corse: sul MainActor, senza punti di
/// sospensione, un'operazione arriva in fondo prima che la successiva parta.
/// Qui ogni chiamata cede il controllo, come farebbe la rete.
@MainActor
final class SuspendingCheckoutStore: CheckoutOrderDataStore, CheckoutPaymentDataStore, CheckoutLoyaltyDataStore {
    var payments: [Payment] = []
    var fiscalDocuments: [FiscalDocument] = []
    private let suspended: Bool
    private let orderId = CheckoutFixtures.orderId

    init(suspended: Bool = false) {
        self.suspended = suspended
    }

    func makeModel(fiscal: any FiscalDevice, terminal: (any PaymentDevice)? = nil) -> CheckoutModel {
        CheckoutModel(
            orderId: orderId, staffId: nil, orders: self, checkout: self,
            loyalty: self, fiscal: fiscal, terminal: terminal
        )
    }

    private func settle() async {
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(5))
    }

    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        await settle()
        return CheckoutBillData(
            order: Order(
                id: orderId,
                tableId: nil,
                channel: .sala,
                covers: 0,
                status: suspended ? .chiuso : .aperto,
                settledCustomerId: suspended
                    ? UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")
                    : nil,
                openedAt: Date(timeIntervalSince1970: 0)
            ),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderID)]
        )
    }

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] {
        await settle()
        return payments
    }

    func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID {
        let orderId = payment.orderID
        let method = payment.method
        let amountCents = payment.amount.cents
        let posReference = payment.posReference
        let fiscalDocument = payment.fiscalDocument
        let staffId = payment.staffID
        let customerId = payment.customerID
        await settle()
        let id = UUID()
        payments.append(Payment(
            id: id, orderId: orderId, method: method, amountCents: amountCents,
            posReference: posReference, fiscalDocument: fiscalDocument,
            customerId: customerId, staffId: staffId, createdAt: Date(timeIntervalSince1970: 1)
        ))
        return id
    }

    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure) { await settle() }
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) { await settle() }

    func recordFiscalDocument(
        _ record: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID {
        await settle()
        let id = UUID()
        fiscalDocuments.append(FiscalDocument(
            id: id,
            kind: record.kind,
            orderId: record.orderID,
            parentDocumentId: record.parentDocumentID,
            docNumber: record.docNumber,
            docDate: Date(timeIntervalSince1970: 0),
            totalCents: record.total.cents,
            transmissionStatus: record.transmission.status,
            transmissionDetail: record.transmission.detail,
            createdAt: Date(timeIntervalSince1970: 0)
        ))
        return id
    }

    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [FiscalDocument] {
        await settle()
        return fiscalDocuments
    }

    func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints? { nil }
    func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints? { nil }
    func settings() async throws(CheckoutDataFailure) -> LoyaltySettings { .standard }
    func redeemAsPayment(
        customerId: UUID, orderId: UUID, points: Int, staffId: UUID?
    ) async throws(CheckoutDataFailure) -> Int { 0 }
}

/// RT che conta i documenti battuti, per dimostrare che non ne escono due.
@MainActor
final class CountingFiscalDevice: FiscalDevice {
    let id = HardwareDeviceID("test-counting-fiscal")
    func status() async -> HardwareStatus { .ready }

    private(set) var receipts: [FiscalReceipt] = []

    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        await Task.yield()
        receipts.append(receipt)
        return FiscalOutcome(documentNumber: "DOC-\(receipts.count)")
    }

    func dailyClose() async throws {}
    func checkHealth() async throws {}
}

/// POS lento: tiene occupata la cassa quanto basta perche' un secondo incasso
/// possa provare a passare.
struct SlowPaymentDevice: PaymentDevice {
    let id = HardwareDeviceID("test-slow-pos")
    func status() async -> HardwareStatus { .ready }

    func pay(_ amount: Money) async throws -> PaymentOutcome {
        try await Task.sleep(for: .milliseconds(30))
        return .approved(reference: "POS-SLOW")
    }
}

/// Un'anagrafica punti che tiene un **registro**, come il database vero.
///
/// Il saldo è la somma dei movimenti, non un contatore: è l'unico modo perché il
/// test possa distinguere «il riscatto non è avvenuto» da «il riscatto è avvenuto
/// e qualcuno ha rimesso a posto il numero».
@MainActor
final class RegistroPuntiStore: CheckoutOrderDataStore, CheckoutPaymentDataStore, CheckoutLoyaltyDataStore {
    /// Se `true`, la transazione remota fallisce **per intero**, come farebbe un
    /// `rollback`: né punti scalati, né pagamento registrato.
    var laTransazioneFallisce = false
    private(set) var chiamateRiscatto = 0
    private(set) var movimenti: [Int] = []
    private(set) var payments: [Payment] = []
    private let orderId = CheckoutFixtures.orderId
    private lazy var cliente = CustomerPoints.preview("Rossi", punti: 0)

    var puntiCliente: Int { movimenti.reduce(0, +) }
    var clienteId: UUID { cliente.customerId }

    func accreditaPuntiIniziali(_ punti: Int) { movimenti.append(punti) }

    func makeModel() -> CheckoutModel {
        CheckoutModel(
            orderId: orderId, staffId: nil, orders: self, checkout: self,
            loyalty: self, fiscal: MockFiscalDevice(), terminal: nil
        )
    }

    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        await Task.yield()
        return CheckoutBillData(
            order: Order(
                id: orderId, tableId: nil, channel: .sala, covers: 0,
                status: .aperto, openedAt: Date(timeIntervalSince1970: 0)
            ),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderID)]
        )
    }

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] {
        await Task.yield()
        return payments
    }

    func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID {
        let orderId = payment.orderID
        let method = payment.method
        let amountCents = payment.amount.cents
        let posReference = payment.posReference
        let fiscalDocument = payment.fiscalDocument
        let staffId = payment.staffID
        let customerId = payment.customerID
        await Task.yield()
        let id = UUID()
        payments.append(Payment(
            id: id, orderId: orderId, method: method, amountCents: amountCents,
            posReference: posReference, fiscalDocument: fiscalDocument,
            customerId: customerId, staffId: staffId, createdAt: Date(timeIntervalSince1970: 1)
        ))
        return id
    }

    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure) {}
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) {}
    func recordFiscalDocument(
        _ record: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID { UUID() }
    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [FiscalDocument] { [] }

    func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints? { try await byId(clienteId) }
    func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints? {
        CustomerPoints.preview("Rossi", punti: puntiCliente)
    }
    func settings() async throws(CheckoutDataFailure) -> LoyaltySettings { .standard }

    /// I due passi vivono o muoiono insieme, come la transazione del database.
    func redeemAsPayment(
        customerId: UUID, orderId: UUID, points: Int, staffId: UUID?
    ) async throws(CheckoutDataFailure) -> Int {
        await Task.yield()
        chiamateRiscatto += 1
        let cents = points * LoyaltySettings.standard.pointValueCents
        if laTransazioneFallisce { throw .connectivity("network-down") }
        movimenti.append(-points)
        _ = try await recordPayment(CheckoutPaymentIntake(
            orderID: orderId, method: .altro, amount: Money(cents: cents),
            staffID: staffId, customerID: customerId
        ))
        return cents
    }
}
