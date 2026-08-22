import Foundation
import Testing
import EMCore
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

@MainActor
struct CheckoutModelDependencyTests {
    @Test func uncertainCheckoutMutationRemainsTyped() {
        let failure = CheckoutDataFailure.mutationMayHaveCommitted("cancelled")

        #expect(failure.mutationDisposition == .mayHaveCommitted)
    }

    @Test func loadReadsOneCoherentBill() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 2, coverChargeCents: 150),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()

        #expect(model.bill.total == Money(cents: 1_100))
        #expect(stores.orderRequests == 1)
    }

    @Test func dependencyInitializerLoadsAndSettlesWithoutSupabase() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 1, coverChargeCents: 250),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, vatRate: 10.00, orderId: orderId)]
        )
        let fiscal = FakeFiscalDevice()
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

        let emission = try await model.settle()
        let receipt = try #require(fiscal.receipts.first)
        #expect(emission.documentNumber == "DOC-1")
        #expect(emission.stampedOrder)
        #expect(emission.recordedDocumentId != nil)
        #expect(!emission.needsReconciliation)
        #expect(model.phase == .settled(emission))
        #expect(model.eventLog.contains(.fiscalEmissionSucceeded(emission)))
        #expect(receipt.lines.map(\.department) == [8, 9])
    }

    @Test func fiscalEmissionReportsRegistryFailureForReconciliation() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)],
            recordFiscalDocumentError: FakeCheckoutDataStoreError.registryUnavailable
        )
        let fiscal = FakeFiscalDevice()
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: fiscal,
            terminal: nil
        )

        await model.load()
        _ = await model.takeCash(model.outstanding)

        let emission = try await model.settle()

        #expect(emission.documentNumber == "DOC-1")
        #expect(emission.stampedOrder)
        #expect(emission.recordedDocumentId == nil)
        #expect(emission.registryFailureMessage != nil)
        #expect(emission.needsReconciliation)
        #expect(model.lastFiscalEmission == emission)
        #expect(model.phase == .needsReconciliation(emission))
        #expect(model.eventLog.contains(.reconciliationRequired(emission)))
        #expect(fiscal.receipts.count == 1)
    }

    @Test func pendingFiscalReconciliationBlocksDirectPaymentRecording() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let emission = FiscalEmissionResult(
            kind: .scontrino,
            orderId: orderId,
            parentDocumentId: nil,
            documentNumber: "DOC-2",
            total: Money(cents: 800),
            transmissionStatus: .ok,
            transmissionDetail: nil,
            rawResponse: nil,
            stampedOrder: true,
            recordedDocumentId: nil,
            registryFailureMessage: "offline"
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        model.lastFiscalEmission = emission
        let result = await model.takeCash(Money(cents: 100))

        #expect(result == .failed(.checkout(.needsReconciliation(emission))))
        #expect(model.payments.isEmpty)
        #expect(model.phase == .needsReconciliation(emission))
        #expect(model.eventLog.contains(.reconciliationRequired(emission)))
    }

    @Test func checkoutPublishesOperationalEventsAndTrimsTheLog() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil,
            configuration: CheckoutConfiguration(maximumEventLogCount: 5)
        )

        await model.load()
        #expect(model.phase == .ready)
        #expect(model.capabilities.canRecordPayment)
        #expect(!model.capabilities.canSettle)
        #expect(model.capabilities.requiresCustomerForSuspension)

        _ = await model.takeCash(Money(cents: 300))
        #expect(model.phase == .partiallyPaid(outstanding: Money(cents: 500)))
        #expect(model.capabilities.canRecordPayment)
        #expect(!model.capabilities.canSettle)

        _ = await model.takeCash(model.outstanding)
        #expect(model.phase == .fullyPaidNotFiscalized)
        #expect(!model.capabilities.canRecordPayment)
        #expect(model.capabilities.canSettle)
        #expect(model.capabilities.canEmitFiscalDocument)
        #expect(model.eventLog.count <= 5)
        #expect(model.eventLog.contains(where: { event in
            switch event {
            case .paymentRecorded(let method, let amount, _):
                method == .contanti && amount == Money(cents: 500)
            default:
                false
            }
        }))
    }

    @Test func paymentPolicyDisablesUnavailableMethods() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil,
            configuration: CheckoutConfiguration(
                paymentPolicy: CheckoutPaymentPolicy(enabledMethods: [.contanti])
            )
        )

        await model.load()

        #expect(model.capabilities.canTakeCash)
        #expect(!model.capabilities.canTakeElectronic)
        #expect(!model.capabilities.canTakeVoucher)

        let outcome = await model.takeElectronic(Money(cents: 800))
        if case .approved = outcome {
            #expect(Bool(false))
        }
        #expect(model.lastFailure == .paymentMethodDisabled(.pos))
    }

    @Test func cashOverpaymentRecordsOutstandingAndExposesChangeDue() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil,
            configuration: CheckoutConfiguration(
                paymentPolicy: CheckoutPaymentPolicy(acceptsCashOverpaymentWithChange: true)
            )
        )

        await model.load()
        let result = await model.takeCash(Money(cents: 1_000))

        guard case .succeeded(let session) = result else {
            #expect(Bool(false))
            return
        }
        #expect(session.outstanding == .zero)
        #expect(model.payments.first?.amountCents == 800)
        #expect(model.lastChangeDue == Money(cents: 200))
        #expect(model.eventLog.contains(.changeDue(Money(cents: 200))))
    }

    @Test func remainingCashCommandUsesOutstandingAndUpdatesRegisterSummary() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        _ = await model.takeCash(Money(cents: 300))
        #expect(model.recommendedAction == .collectPayment(amount: Money(cents: 500), methods: [.contanti, .pos, .buonoPasto]))
        #expect(model.tenderSuggestions(for: .contanti).first?.tendered == Money(cents: 500))
        #expect(model.operationalSnapshot.registerSummary.cashTotal == Money(cents: 300))
        #expect(model.operationalSnapshot.recommendedAction == model.recommendedAction)
        #expect(model.repairSuggestions == [.collectOutstanding(Money(cents: 500))])
        _ = await model.takeRemainingCash()

        #expect(model.registerSummary.cashTotal == Money(cents: 800))
        #expect(model.registerSummary.outstanding == .zero)
        #expect(model.recommendedAction == .settle)
    }

    @Test func retailScenarioBlocksSuspendedBills() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil,
            configuration: CheckoutConfiguration(scenario: .retail)
        )

        await model.load()

        #expect(!model.capabilities.canSuspend)
        #expect(model.capabilities.disabledReasons.contains(.suspendedBillsNotSupported(.retail)))
        await #expect(throws: CheckoutFailure.checkout(.suspendedBillsNotSupported(.retail))) {
            try await model.suspend()
        }
    }

    @Test func modelExposesReadinessAndSettlementPreview() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        #expect(!model.settlementReadiness.isReady)

        _ = await model.takeCash(model.outstanding)
        let preview = try model.previewSettlementReceipt()

        #expect(model.settlementReadiness.isReady)
        #expect(preview.kind == .scontrino)
        #expect(preview.receipt.total == Money(cents: 800))
    }

    @Test func modelSuggestsRecoveryActionsForReconciliation() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)],
            recordFiscalDocumentError: FakeCheckoutDataStoreError.registryUnavailable
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        _ = await model.takeCash(model.outstanding)
        let emission = try await model.settle()

        #expect(model.recoveryActions.contains(.retryFiscalDocumentRegistration(emission)))
        #expect(model.capabilities.disabledReasons.contains(.needsReconciliation(emission)))
        await #expect(throws: CheckoutFailure.checkout(.needsReconciliation(emission))) {
            try await model.settle()
        }
    }

    @Test func modelAttemptsOnlySafeRepairsWhenPolicyAllowsIt() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [],
            orderError: FakeCheckoutDataStoreError.repositoryUnavailable
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil,
            configuration: CheckoutConfiguration(
                orchestrationPolicy: CheckoutOrchestrationPolicy(
                    autoRepairPolicy: AutoRepairPolicy(
                        maximumImmediateAttempts: 2,
                        initialDelay: .zero,
                        maximumDelay: .zero
                    )
                )
            )
        )

        await model.load()
        #expect(stores.orderRequests == 1)
        #expect(model.safeRepairSuggestions == [.reloadSession])

        let attempted = await model.attemptSafeRepairs()

        #expect(attempted == [
            .exhausted(
                suggestion: .reloadSession,
                attempts: 2,
                failure: .repository(String(describing: FakeCheckoutDataStoreError.repositoryUnavailable))
            ),
        ])
        #expect(stores.orderRequests == 3)
    }

    @Test func modelDoesNotAttemptSafeRepairsWhenPolicyDisablesThem() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [],
            orderError: FakeCheckoutDataStoreError.repositoryUnavailable
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil,
            configuration: CheckoutConfiguration(
                orchestrationPolicy: CheckoutOrchestrationPolicy(
                    automaticallyAttemptsSafeRepairs: false,
                    autoRepairPolicy: AutoRepairPolicy(
                        maximumImmediateAttempts: 2,
                        initialDelay: .zero,
                        maximumDelay: .zero
                    )
                )
            )
        )

        await model.load()
        let attempted = await model.attemptSafeRepairs()

        #expect(attempted.isEmpty)
        #expect(stores.orderRequests == 1)
    }

    @Test func protectedRepairIsReportedWithoutChangingMoneyOrFiscalState() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        let outcome = await model.attemptRepair(.collectOutstanding(Money(cents: 800)))

        #expect(outcome == .protected(suggestion: .collectOutstanding(Money(cents: 800))))
        #expect(model.payments.isEmpty)
        #expect(model.fiscalDocuments.isEmpty)
    }

    @Test func modelVoidsLastPaymentWhenStoreSupportsReversal() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        _ = await model.takeCash(Money(cents: 300))
        #expect(model.canVoidLastPayment)

        let result = await model.voidLastPayment()

        guard case .succeeded(let session) = result else {
            #expect(Bool(false))
            return
        }
        #expect(session.payments.isEmpty)
        #expect(session.outstanding == Money(cents: 800))
        #expect(model.eventLog.contains(where: { event in
            if case .paymentVoided = event {
                return true
            }
            return false
        }))
    }

    @Test func lockedSessionBlocksCheckoutMutations() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        let lock = CheckoutSessionLockStatus.locked(
            stationName: "Cassa 2",
            staffName: "Sara",
            acquiredAt: Date(timeIntervalSince1970: 1)
        )
        model.updateSessionLockStatus(lock)

        let result = await model.takeCash(Money(cents: 100))

        #expect(result == .failed(.sessionLocked(lock)))
        #expect(model.payments.isEmpty)
        #expect(model.lastFailure == .sessionLocked(lock))
    }

    @Test func approvedElectronicPaymentReportsLocalRecordingFailure() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)],
            recordPaymentError: FakeCheckoutDataStoreError.paymentWriteUnavailable
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: ApprovingPaymentDevice()
        )

        await model.load()
        let outcome = await model.takeElectronic(Money(cents: 800))

        guard case .declined(let reason) = outcome else {
            #expect(Bool(false))
            return
        }
        #expect(reason.localizedStandardContains("POS-OK"))
        #expect(model.payments.isEmpty)
        #expect(model.lastFailure == .electronicPaymentRecordingFailed(
            reference: "POS-OK",
            reason: CheckoutFailure.repository(String(describing: FakeCheckoutDataStoreError.paymentWriteUnavailable)).displayMessage
        ))
    }

    @Test func uncertainPaymentMutationRequiresReconciliationInsteadOfRetry() async throws {
        let orderId = CheckoutFixtures.orderId
        let uncertain = EMCoreError.cancelled(.mayHaveCommitted)
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)],
            recordPaymentError: uncertain
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        let result = await model.takeCash(Money(cents: 800))

        #expect(result == .failed(.mutationOutcomeUncertain("cancelled")))
        #expect(model.lastFailure == .mutationOutcomeUncertain("cancelled"))
        #expect(model.safeRepairSuggestions.isEmpty)
    }

    @Test func concurrentSettlementDoesNotEmitDuplicateFiscalReceipts() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let fiscal = SlowFiscalDevice()
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: fiscal,
            terminal: nil
        )

        await model.load()
        _ = await model.takeCash(model.outstanding)
        let firstSettlement = Task { @MainActor in
            try await model.settle()
        }
        try await Task.sleep(for: .milliseconds(10))

        await #expect(throws: CheckoutFailure.fiscalEmissionAlreadyInProgress(.scontrino)) {
            try await model.settle()
        }
        let emission = try await firstSettlement.value

        #expect(emission.documentNumber == "SLOW-1")
        #expect(fiscal.receipts.count == 1)
    }

    @Test func missingCardEventDoesNotRetainCardCode() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        let attached = await model.attachCard("SECRET-CARD-CODE")

        #expect(!attached)
        #expect(model.eventLog.contains(.cardNotFound))
    }

    @Test func cashierQuotesClampTipAndDiscounts() {
        let total = Money(cents: 1_000)
        let tip = checkoutTipQuote(baseTotal: total, percentage: 10)
        let discount = checkoutDiscountQuote(baseTotal: total, percentage: 150)

        #expect(tip.tip == Money(cents: 100))
        #expect(tip.grandTotal == Money(cents: 1_100))
        #expect(discount.discount == total)
        #expect(discount.discountedTotal == .zero)
    }

    @Test func modelTracksOperatorNotesLocksAndOfflineCommands() async throws {
        let orderId = CheckoutFixtures.orderId
        let stores = try FakeCheckoutDataStore(
            order: checkoutOrder(id: orderId, covers: 0, coverChargeCents: 0),
            lines: [CheckoutFixtures.orderLine("Margherita", cents: 800, orderId: orderId)]
        )
        let model = CheckoutModel(
            orderId: orderId,
            staffId: nil,
            orders: stores,
            checkout: stores,
            loyalty: stores,
            fiscal: FakeFiscalDevice(),
            terminal: nil
        )

        await model.load()
        let note = try #require(model.addOperatorNote("Cliente chiede copia cortesia"))
        model.updateSessionLockStatus(.locked(stationName: "Cassa 2", staffName: "Sara", acquiredAt: Date(timeIntervalSince1970: 1)))
        model.enqueueOfflineCommand(.addOperatorNote(note))

        #expect(model.operatorNotes == [note])
        #expect(!model.allowsLocalCheckoutActions)
        #expect(model.offlineCommands == [.addOperatorNote(note)])

        model.removeOfflineCommands(withIDs: Set(model.offlineCommands.map(\.id)))
        #expect(model.offlineCommands.isEmpty)
    }

    private func checkoutOrder(id: UUID, covers: Int, coverChargeCents: Int) throws -> Order {
        try TestJSON.decoder.decode(Order.self, from: Data("""
        {"id":"\(id.uuidString)","table_id":null,"channel":"sala",
         "covers":\(covers),"cover_charge_cents":\(coverChargeCents),
         "waiter_id":null,"price_list_id":null,"status":"aperto",
         "settled_customer_id":null,"opened_at":"2026-08-10T07:00:00+00:00","closed_at":null}
        """.utf8))
    }
}

@MainActor
private final class FakeCheckoutDataStore: CheckoutOrderDataStore, CheckoutPaymentReversalDataStore, CheckoutLoyaltyDataStore {
    private let storedOrder: Order
    private let storedLines: [OrderLine]
    private let orderError: CheckoutDataFailure?
    private let recordPaymentError: CheckoutDataFailure?
    private let recordFiscalDocumentError: CheckoutDataFailure?
    private var storedPayments: [Payment] = []
    private(set) var orderRequests = 0

    init(
        order: Order,
        lines: [OrderLine],
        orderError: (any Error)? = nil,
        recordPaymentError: (any Error)? = nil,
        recordFiscalDocumentError: (any Error)? = nil
    ) {
        self.storedOrder = order
        self.storedLines = lines
        self.orderError = Self.dataFailure(orderError)
        self.recordPaymentError = Self.dataFailure(recordPaymentError)
        self.recordFiscalDocumentError = Self.dataFailure(recordFiscalDocumentError)
    }

    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        orderRequests += 1
        if let orderError {
            throw orderError
        }
        return CheckoutBillData(order: storedOrder, lines: storedLines)
    }

    @MainActor
    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] {
        storedPayments
    }

    @MainActor
    func voidPayment(id: UUID, orderId: UUID, staffId: UUID?) async throws(CheckoutDataFailure) {
        storedPayments.removeAll { $0.id == id && $0.orderId == orderId }
    }

    @MainActor
    func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws(CheckoutDataFailure) -> UUID {
        if let recordPaymentError {
            throw recordPaymentError
        }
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

    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure) {}

    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) {}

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
    ) async throws(CheckoutDataFailure) -> UUID {
        if let recordFiscalDocumentError {
            throw recordFiscalDocumentError
        }
        return UUID()
    }

    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [FiscalDocument] {
        []
    }

    func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints? {
        nil
    }

    func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints? {
        nil
    }

    func settings() async throws(CheckoutDataFailure) -> LoyaltySettings {
        .standard
    }

    func redeemAsPayment(
        customerId: UUID, orderId: UUID, points: Int, staffId: UUID?
    ) async throws(CheckoutDataFailure) -> Int {
        0
    }

    private static func dataFailure(_ error: (any Error)?) -> CheckoutDataFailure? {
        guard let error else { return nil }
        if let failure = error as? CheckoutDataFailure { return failure }
        if let failure = error as? EMCoreError { return CheckoutDataFailure(failure) }
        return .backend(String(describing: error))
    }
}

private struct ApprovingPaymentDevice: PaymentDevice {
    let id = HardwareDeviceID("test-approving-pos")
    func status() async -> HardwareStatus { .ready }

    func pay(_ amount: Money) async throws -> PaymentOutcome {
        .approved(reference: "POS-OK")
    }
}

@MainActor
private final class SlowFiscalDevice: FiscalDevice {
    let id = HardwareDeviceID("test-slow-fiscal")
    func status() async -> HardwareStatus { .ready }

    private(set) var receipts: [FiscalReceipt] = []

    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        try await Task.sleep(for: .milliseconds(50))
        receipts.append(receipt)
        return FiscalOutcome(documentNumber: "SLOW-\(receipts.count)")
    }

    func dailyClose() async throws {}
    func checkHealth() async throws {}
}

private enum FakeCheckoutDataStoreError: Error, Equatable {
    case repositoryUnavailable
    case paymentWriteUnavailable
    case registryUnavailable
}
