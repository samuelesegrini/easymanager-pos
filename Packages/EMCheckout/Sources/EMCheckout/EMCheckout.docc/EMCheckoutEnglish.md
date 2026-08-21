# EMCheckout in English

A quick English guide to the checkout package.

## Overview

`EMCheckout` closes a restaurant order. It loads the bill, records payments,
issues the fiscal receipt through the cash register, and keeps the order,
payments, loyalty customer, suspended balances, and fiscal document register in
sync.

The package is intentionally conservative around money and fiscal documents:

- **Money is integer money.** Amounts use `Money` in cents. No floating-point
  totals are used for checkout decisions.
- **One order, one sales receipt.** Split and mixed payments become payment lines
  of the same fiscal document.
- **Suspended bills are not second sales.** A suspended bill first emits a sales
  document with the unpaid amount as `nonRiscosso`. Later settlement emits a
  balance document that references the original receipt.

Use ``CheckoutView`` for the standard screen, or drive ``CheckoutModel`` directly
for custom flows.

```swift, showLineNumbers
let model = CheckoutModel(
    client: client,
    orderId: order.id,
    staffId: staff.id,
    fiscal: fiscalRegister,
    terminal: paymentTerminal
)

await model.load()
await model.takeCash(model.outstanding)
try await model.settle()
```

## Standard flow

1. Build a ``CheckoutModel`` or present ``CheckoutView``.
2. Call ``CheckoutModel/load()`` to read the order, lines, cover charge,
   existing payments, loyalty settings, and suspended state.
3. Record cash, electronic, voucher, or loyalty payments.
4. When ``CheckoutModel/outstanding`` reaches zero, call ``CheckoutModel/settle()``.
5. If the guest will pay later, attach a customer and call ``CheckoutModel/suspend()``.

## Important rules

| Rule | API | Why it matters |
| --- | --- | --- |
| The cover charge is part of the bill | ``Bill/total`` | A receipt without cover charge would not match the amount due. |
| Splits must sum exactly | ``splitEqually(_:ways:)`` | The table cannot close with an invisible cent left over. |
| External split input should be validated | ``validatedSplitEqually(_:ways:)`` | Invalid input becomes a typed error instead of a precondition failure. |
| Payments cannot overpay the remaining amount | ``validatePaymentRecording(method:amount:outstanding:)`` | Cash and card do not create implicit change records. |
| Vouchers do not give change | ``voucherAmount(value:count:outstanding:)`` | Only the amount absorbed by the bill is recorded. |
| Fiscal documents should be balanced | ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` | The cash register receives matching lines and payments. |

## Fiscal profile

The default fiscal profile is ``FiscalProfile/italianRestaurant``. It maps 4%,
10%, and 22% VAT rates to register departments 1, 2, and 3, and uses 10% VAT for
the cover charge. If a location has a different RT setup, pass an explicit
``FiscalProfile`` when building the receipt.

## More English material

Read <doc:CheckoutAPIMapEnglish> for a compact API map. The rest of the catalog
is currently written in Italian because the product, legal context, and UI copy
are Italian-first.

## Optional traits

`FiscalDiagnostics` exposes fiscal document diagnostics. `MockHardware` exposes
deterministic fiscal register, payment terminal, and barcode-source doubles.
`PreviewSupport` enables `MockHardware` and adds fixtures plus a demo checkout
screen that does not require Supabase or real devices.

## Topics

### Primary API

- ``CheckoutView``
- ``CheckoutModel``
- ``CheckoutSession``

### Money and bills

- ``Bill``
- ``BillItem``
- ``outstanding(total:payments:)``
- ``splitEqually(_:ways:)``
- ``splitByConsumption(_:parts:)``

### Fiscal documents

- ``FiscalProfile``
- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``settlementFiscalDocumentKind(isSuspended:)``

### Errors

- ``CheckoutFailure``
- ``CheckoutError``
- ``CheckoutInputError``
