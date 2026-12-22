# ``EMCheckout``

A backend-neutral checkout engine with exact money, explicit recovery, and
feature-owned payment and fiscal ports.

## Overview

`EMCheckout` owns payment records, fiscal records, settlement policy, and the
workflow that coordinates them. It consumes Order Taking order values, Loyalty
customer/settings values, and `Money`, but it does not import the private app,
Supabase, SwiftUI, raw hardware protocols, or Italian fiscal types.

Applications provide the small data-store protocols plus
``CheckoutPaymentAuthorizing`` and ``CheckoutFiscalIssuing``. Optional products
add SwiftUI (`EMCheckoutUI`), Italian HardwareHub adapters
(`EMCheckoutFiscalIT`), and deterministic fixtures (`EMCheckoutTesting`).

## Topics

### Checkout workflow

- ``CheckoutModel``
- ``CheckoutConfiguration``
- ``CheckoutOrchestrationPolicy``
- ``CheckoutAutoRepairPolicy``
- ``CheckoutScenario``
- ``CheckoutSession``
- ``CheckoutPhase``
- ``CheckoutOperation``
- ``CheckoutCommand``
- ``CheckoutEvent``
- ``CheckoutActionResult``
- ``CheckoutState``
- ``CheckoutActions``

### Bill and payment policy

- ``Bill``
- ``BillItem``
- ``ItemSplit``
- ``ValidatedBill``
- ``BillValidationError``
- ``Payment``
- ``CheckoutPaymentMethod``
- ``CheckoutPaymentPolicy``
- ``CheckoutPaymentQuote``
- ``CheckoutTenderSuggestion``
- ``CheckoutTipQuote``
- ``CheckoutManualDiscountQuote``
- ``CheckoutCourtesyBill``

### Readiness and recovery

- ``CheckoutCapabilities``
- ``CheckoutReadiness``
- ``CheckoutBlocker``
- ``CheckoutIntent``
- ``CheckoutRecoveryAction``
- ``CheckoutRepairSuggestion``
- ``CheckoutManualReviewReason``
- ``CheckoutRepairOutcome``
- ``CheckoutActionRecommendation``
- ``CheckoutCompletionPreference``
- ``CheckoutFailure``
- ``CheckoutError``
- ``CheckoutInputError``

### Persistence seams

- ``CheckoutStores``
- ``CheckoutStoreCapabilities``
- ``CheckoutOrderDataStore``
- ``CheckoutPaymentDataStore``
- ``CheckoutPaymentReversalDataStore``
- ``CheckoutCashierAdjustmentDataStore``
- ``CheckoutTerminalAttemptDataStore``
- ``CheckoutLoyaltyDataStore``
- ``CheckoutBillData``
- ``CheckoutPaymentIntake``
- ``CheckoutFiscalRecord``
- ``CheckoutDataFailure``

### Electronic payment port

- ``CheckoutPaymentAuthorizing``
- ``CheckoutPaymentAuthorization``
- ``CheckoutPaymentNotSent``
- ``CheckoutTerminalInquiryUnsupported``
- ``CheckoutTerminalRecord``
- ``CheckoutTerminalAttempt``
- ``CheckoutTerminalChoice``
- ``CheckoutTerminalResolution``
- ``CheckoutTerminalFinding``
- ``CheckoutTerminalDecision``

### Fiscal port and records

- ``CheckoutFiscalIssuing``
- ``CheckoutFiscalNotPrinted``
- ``CheckoutReceiptCustomer``
- ``CheckoutVATAmount``
- ``CheckoutFiscalDocument``
- ``CheckoutFiscalReceipt``
- ``CheckoutFiscalRefund``
- ``CheckoutRefundPlan``
- ``CheckoutRefundedItem``
- ``CheckoutFiscalIssuance``
- ``CheckoutFiscalTransmission``
- ``CheckoutFiscalPaymentMethod``
- ``CheckoutFiscalValidationFailure``
- ``CheckoutFiscalEmitter``
- ``CheckoutFiscalPreview``
- ``FiscalEmissionResult``
- ``FiscalDocument``
- ``FiscalDocumentKind``
- ``TransmissionStatus``
- ``CheckoutTransmissionOutcome``
- ``FiscalReceiptValidationError``
- ``FiscalDepartmentMap``
- ``FiscalProfile``
- ``CheckoutRegisterSummary``

### Optional surface

Enable the `FiscalDiagnostics` package trait to expose
`FiscalReceiptDiagnostics` and `diagnostics(for:)`. The separate
`EMCheckoutTesting` product provides `MockCheckoutFiscalDevice`,
`MockCheckoutPaymentDevice`, `UnresponsiveCheckoutPaymentDevice`,
`CheckoutPreviewFixture`, and `InMemoryCheckoutStore`.
