import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import EMCheckout

@MainActor
struct CheckoutModelDependencyTests {
    @Test func dependencyInitializerLoadsAndSettlesWithoutSupabase() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 1, coverChargeCents: 250),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, vatRate: 10.00, orderId: orderId)]
        )
        let fiscal = FakeFiscalRegister()
        let profile = FiscalProfile(
            departmentMap: FiscalDepartmentMap(departmentsByVatRate: [10.00: 8, 22.00: 9], defaultDepartment: 7),
            coverChargeVatRate: 22.00
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: fiscal,
            terminal: nil,
            configuration: CheckoutConfiguration(fiscalProfile: profile)
        )

        await model.load()
        #expect(model.bill.total == Money(cents: 1050))

        let result = await model.takeCash(model.outstanding)
        guard case .succeeded(let session) = result else {
            #expect(Bool(false))
            return
        }
        #expect(session.outstanding == .zero)

        try await model.settle()
        let receipt = try #require(fiscal.receipts.first)
        #expect(receipt.lines.map(\.department) == [8, 9])
    }

    private func checkoutOrder(id: UUID, covers: Int, coverChargeCents: Int) throws -> Order {
        try EMJSON.decoder.decode(Order.self, from: Data("""
        {"id":"\(id.uuidString)","table_id":null,"channel":"sala",
         "covers":\(covers),"cover_charge_cents":\(coverChargeCents),
         "waiter_id":null,"price_list_id":null,"status":"aperto",
         "settled_customer_id":null,"opened_at":"2026-08-10T07:00:00+00:00","closed_at":null}
        """.utf8))
    }
}

private actor FakeCheckoutDataStore: CheckoutOrderDataStore, CheckoutPaymentDataStore, CheckoutLoyaltyDataStore {
    private let storedOrder: Order
    private let storedLines: [OrderLine]
    private var storedPayments: [Payment] = []

    init(order: Order, lines: [OrderLine]) {
        self.storedOrder = order
        self.storedLines = lines
    }

    func order(id: UUID) async throws -> Order {
        storedOrder
    }

    func lines(orderId: UUID) async throws -> [OrderLine] {
        storedLines
    }

    func payments(orderId: UUID) async throws -> [Payment] {
        storedPayments
    }

    func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws -> UUID {
        let id = UUID()
        storedPayments.append(Payment(
            id: id,
            orderId: orderId,
            method: method,
            amountCents: amountCents,
            posReference: posReference,
            fiscalDocument: fiscalDocument,
            customerId: customerId,
            staffId: staffId,
            createdAt: Date(timeIntervalSince1970: 1)
        ))
        return id
    }

    func stampFiscalDocument(orderId: UUID, document: String) async throws {}

    func suspendOrder(orderId: UUID, customerId: UUID) async throws {}

    func recordFiscalDocument(
        kind: FiscalDocumentKind,
        orderId: UUID?,
        parentDocumentId: UUID?,
        docNumber: String?,
        totalCents: Int,
        transmissionStatus: TransmissionStatus,
        transmissionDetail: String?,
        rawResponse: String?,
        staffId: UUID?
    ) async throws -> UUID {
        UUID()
    }

    func fiscalDocuments(orderId: UUID) async throws -> [FiscalDocument] {
        []
    }

    func byCard(_ code: String) async throws -> CustomerPoints? {
        nil
    }

    func byId(_ id: UUID) async throws -> CustomerPoints? {
        nil
    }

    func settings() async throws -> LoyaltySettings {
        .standard
    }

    func redeem(customerId: UUID, points: Int) async throws -> Int {
        0
    }
}
