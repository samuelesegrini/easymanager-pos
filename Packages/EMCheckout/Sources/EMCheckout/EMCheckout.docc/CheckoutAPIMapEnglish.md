# Checkout API Map

A compact English map of the public API surface.

## Overview

This page is for engineers who need to find the right type or function quickly.
For a narrative introduction, start with <doc:EMCheckoutEnglish>.

## UI and state

Use ``CheckoutView`` for the packaged SwiftUI checkout screen. It owns a
``CheckoutModel`` in `@State` and loads the session in `.task`.

Use ``CheckoutModel`` directly when building custom UI, automation, or tests. It
is `@MainActor` and `@Observable`, so UI code can read its public state directly:

- ``CheckoutModel/bill``: current bill.
- ``CheckoutModel/payments``: recorded payments.
- ``CheckoutModel/customer``: attached loyalty customer, if any.
- ``CheckoutModel/outstanding``: amount still due.
- ``CheckoutModel/isSuspended``: whether this is a suspended bill being settled.
- ``CheckoutModel/session``: immutable snapshot for tests and diagnostics.
- ``CheckoutModel/lastFailure``: typed latest failure.
- ``CheckoutModel/lastError``: user-facing latest failure message.

## Loading and customer attachment

Call ``CheckoutModel/load()`` before showing totals or recording payments. It
loads order data, existing payments, loyalty settings, and suspended state.

Attach a customer with ``CheckoutModel/attachCustomer(_:)`` when you already have
a customer record, or ``CheckoutModel/attachCard(_:)`` when scanning or typing a
loyalty card code.

## Payment recording

Use these methods on ``CheckoutModel``:

- ``CheckoutModel/takeCash(_:)`` for cash.
- ``CheckoutModel/takeElectronic(_:manualReference:)`` for integrated or manual
  card payment.
- ``CheckoutModel/takeVoucher(value:count:)`` for meal vouchers.
- ``CheckoutModel/redeem(points:)`` for loyalty points.

Use these pure helpers in tests, previews, and validation code:

- ``outstanding(total:payments:)`` to calculate the remaining amount.
- ``validatePaymentRecording(method:amount:outstanding:)`` to reject zero,
  negative, or overpaying payments.
- ``voucherAmount(value:count:outstanding:)`` to cap vouchers at the remaining
  amount.

## Splitting

Use ``splitEqually(_:ways:)`` only when the number of parts is already trusted.
It uses a precondition for invalid input.

Use ``validatedSplitEqually(_:ways:)`` when the number of parts comes from UI,
imports, intents, or any external source.

Use ``splitByConsumption(_:parts:)`` when each guest pays selected order lines.
This function also distributes the cover charge across the parts, because cover
charge is not owned by any single line.

## Fiscal receipt construction

Use ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
for application code. It rejects mismatches between the bill total and payment
lines.

Use ``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` only
when you intentionally need a permissive builder, usually in tests or diagnostic
screens.

Customize department mapping with ``FiscalProfile`` and ``FiscalDepartmentMap``.
Translate persisted payment methods with ``fiscalMethod(_:)``.

## Settlement and suspension

Call ``CheckoutModel/settle()`` only when the outstanding amount is zero. It
prints the fiscal document, stamps the document number on the checkout records,
records the fiscal document, and reloads the session.

Call ``CheckoutModel/suspend()`` when a customer is attached and the outstanding
amount is positive. It prints a fiscal document with the remaining amount as
unpaid, records it, and closes the order under the customer.

Use ``settlementFiscalDocumentKind(isSuspended:)`` when you need to mirror the
same classification outside the model.

## Optional support APIs

Enable the `MockHardware` trait for deterministic device doubles. Enable
`PreviewSupport` for fixture data and a demo checkout screen; that trait also
enables `MockHardware`.

## Topics

### UI and model

- ``CheckoutView``
- ``CheckoutModel``
- ``CheckoutSession``

### Bill operations

- ``Bill``
- ``ValidatedBill``
- ``BillValidationError``
- ``outstanding(total:payments:)``
- ``subtotal(of:in:)``

### Payment operations

- ``validatePaymentRecording(method:amount:outstanding:)``
- ``voucherAmount(value:count:outstanding:)``
- ``CheckoutFailure``

### Fiscal operations

- ``FiscalProfile``
- ``FiscalDepartmentMap``
- ``FiscalReceiptValidationError``
- ``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
