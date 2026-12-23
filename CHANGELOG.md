# Changelog

All notable changes to EasyManagerKit are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `FloorTable.cleaningSince` and the "needs cleaning" state on the floor plan,
  between occupied and reserved.
- `OrderTakingView(sentLines:)` shows what the table has already ordered, and how
  far along it is, below the draft.
- `ReservationsData.stays()` and `ReservationStay`: the editor proposes how long a
  party stays from its size. The requirement has a default implementation that
  keeps proposing two hours.
- `LoyaltyData.profile(customerID:)` and `saveProfile(…)`, with `CustomerProfile`:
  visits, favourite dishes, a note, tags and allergies. Allergies are health data
  and a new text needs the customer's consent. `ClientiView(showsProfiles:)` opens
  the card; both requirements default to `.rejected("unsupported")`.

### Changed

- The agenda reloads every minute while it is on screen, and on pull to refresh.
- The values of `PrecedenzaTavolo` moved to make room for `daPulire`; their order
  is unchanged.

## [1.0.0] - 2026-12-23

The public API is stable from this version: see *Versioning* in the README.

**No driver has been tried on a real device.** Fiscal registers, printers, card
terminals and Bluetooth were only tested against simulated devices. Before taking
real payments, try a sale, a refund and a daily close on your own register. The
Epson ePOS driver refuses receipts with a codice fiscale or a partita IVA.

### Added

- `OrderSessionData.setOrderChannel(orderID:channel:)` switches an open order
  without lines between dine-in and takeaway and returns the price list that
  now applies. The requirement has a default implementation that throws
  `.rejected(code: "unsupported")`, so existing conformances keep compiling.
- `InMemoryOrderTakingStore` records channel changes in `assignedChannels`.
- `ItemSplit`: who pays what when a bill is split by dish. It splits a line by
  units, includes covers, spreads the discount proportionally and never charges
  the same dish twice; the shares always add up to the amount due.
- `EMECR17`, a payment terminal driver for the Italian "Protocollo 17" (ECR17)
  over TCP: the amount reaches the terminal without typing it again. Written
  from public sources and not yet tested on a real terminal.
- Card payments have an uncertain outcome. `CheckoutTerminalAttemptDataStore`
  persists every attempt before the amount leaves, and an unresolved attempt is
  checked against the terminal's last operation before anyone can charge again.
- `CheckoutConfiguration.allowsClosingWithoutReceipt`: a bill can be closed when
  the fiscal register is stopped or missing. The sale is recorded as
  `FiscalDocumentKind.emergenza` with its totals per VAT rate.
- Customer data on the receipt: lottery code, codice fiscale and partita IVA
  are validated before issuing. Drivers refuse what they cannot print.
- `CheckoutFiscalRecord.vatBreakdown` and `.refundMethod`.
- `CashDrawerDevice`, `HardwareHub.assignCashDrawer(to:)` and
  `HardwareHub.openCashDrawer()`.
- `HardwareHub.routePrints(for:to:)` sends a named destination to a printer that
  already serves a department, or to one that serves none.
- `FloorTable.billRequestedAt`: a table that asked for the bill says so on the
  floor plan.
- Courses wait for the dining room. `KitchenLine.isHeld`, `firedAt` and
  `waitingSince`, `KitchenTicket.courses` and `KitchenOverview.inAttesa`: the
  pass shows a held course without counting it as work, and waits are measured
  from the call. `OrderLine.isHeld` marks it on the printed ticket too.
- `KitchenBoard.undoLastTap()` takes back a tap made by mistake, a served dish
  included. `KitchenData.revert(lineID:from:to:)` has a default implementation,
  so existing conformances keep compiling.
- `MenuItem.VariantGroup`, `MenuItem.Variant.group` and
  `MenuItem.unsatisfiedVariantGroup(in:)`: mandatory choices such as the cooking
  of a steak. `OrderDraft.add` refuses a dish without them, and `ComboChoice`
  carries the variants of a dish chosen inside a menu.
- `ReservationStatus.disdetta`: a cancelled reservation frees its table and does
  not count as a no-show.
- `LoyaltyData.exportCustomer(id:)` and `eraseCustomer(id:)` hand over and
  remove a customer's personal data. Both have default implementations that
  throw `.rejected("unsupported")`, so existing conformances keep compiling.
- `ClientiView(managesPersonalData:)` opens a customer's card, from which the
  owner exports or erases their data. Off by default.
- `HardwareHub.hasDevice(role:)` and `HardwareHub.capabilities(role:)` answer from
  the configuration, without asking the devices over the network.
- `CheckoutView` accepts a `title`.
- `EMESCPOS`: thermal printers of any brand, in ESC/POS or Star language. Paper
  width and character set are a `ReceiptPrinterProfile`; `PrinterConnection` lets
  an app bring its own link, such as Bluetooth LE.
- `EMCustomRT`: Custom fiscal registers through their XML web service, with
  sales, refunds, X and Z reports and customer data.
- `EMXonXoff`: fiscal registers that accept the XON/XOFF protocol over the
  network, with one `XonXoffProfile` per brand (Epson, EDIT and DTR). A receipt the
  register does not confirm is reported as unknown, never as issued.
- A checkout can offer several payment terminals: `HardwareHub` accepts additional
  payment devices, `CheckoutModel` takes a list of terminals, and `CheckoutView`
  shows a picker when there is more than one.
- These three drivers are written from public sources and tested against
  simulated devices only.
- `RCHFiscalDevice` reports the document number when the register's counter
  proves which one it is.
- `CheckoutRefundPlan`: what a receipt can still give back. It takes the bill
  discount off each dish, includes covers and starts from what earlier refunds
  returned, so partial refunds never add up to more than the receipt.
- `FiscalOutcome.transmissionDate`: the day of the last transmission, when the
  register reports it. Registers transmit later than they close, so without it an
  outcome may belong to the previous closing. `EpsonFiscalDevice` reads it.
- `CheckoutRefundedItem`, `CheckoutFiscalRefund.items`,
  `CheckoutFiscalRecord.refundedItems` and `FiscalDocument.refundedItems` record
  which dishes went back.
- `CheckoutFiscalEmitter.recordPrintedRefund` records a refund the register
  printed without answering.

### Removed

- **Source breaking:** `FiscalXML.receipt(_:operatorID:)` and
  `FiscalXML.refund(_:operatorID:)`. They trapped on a receipt the register does
  not accept, such as one with a codice fiscale. Use
  `receipt(_:profile:)` and `refund(_:profile:)`, which throw; the profile
  defaults to `.epsonFP`, and `withOperator(_:)` sets the operator.
- **Source breaking:** `FiscalPayment`, which nothing accepted. Use
  `FiscalReceipt.Payment`.
- **Source breaking:** the second set of names on `InventoryOverview`
  (`shoppingList`, `expiringLots`, `productCosts` and their initializer). Use
  `shopping`, `expiring` and `costs`.

### Changed

- **Source breaking:** `OrderLine` no longer defaults `vatRate` to `0`. A caller
  that left it out compiled, and every dish was rung up on the fallback
  department at 22%.
- **Source breaking:** existing enums have new cases, and exhaustive switches over
  them need a branch: `PaymentOutcome`, `ReservationStatus`, `KitchenDataFailure`,
  `FiscalDocumentKind`, `CheckoutFailure`, `CheckoutDataFailure`,
  `CheckoutBlocker`, `CheckoutPhase`, `CheckoutOperation`, `CheckoutIntent`,
  `CheckoutCommand`, `CheckoutEvent`, `CheckoutPaymentAuthorization`,
  `CheckoutManualReviewReason`, `CheckoutRepairSuggestion` and
  `CheckoutActionRecommendation`.
- The checkout's split by line becomes a split by dish built on `ItemSplit`:
  quantities can be split, covers can be chosen and paid dishes leave the list.

### Fixed

- `AsyncStream.mapResourceUpdates` always ends the upstream when its consumer
  stops. A cancellation that arrived while an update was being forwarded left the
  upstream subscription open for as long as someone held it.
- The recommended cash and electronic buttons in the checkout are separate
  controls: they shared a list row, where one tap could trigger both.
- The agenda starts from the hour of the first reservation. When that one was
  not on the hour the list started from the next hour and left it out.
- The order screen fills the width of an iPad in portrait. In the order summary
  the quantity buttons sit below the dish name, so names no longer break
  mid-word and the buttons stay put between taps.
- `PinPadView` keeps its keys together on wide screens, and the kitchen board
  stays at the top of the screen with few tickets.
- `KitchenBoard.arrivals` also counts the first order that lands on an empty
  board, which used to arrive in silence.
- `ReservationsModel` explains a double booking (`23P01`) and a reservation
  over the capacity limit (`EMCAP`) in plain words instead of showing the raw
  database error.
- `OrderDelivery.drain()` skips orders that `deliver(_:)` is still sending, so
  a replay running at the same moment can no longer send and report them twice.

## [0.2.0] - 2026-12-16

### Added

- `FiscalDevice.interimReport()` (rapporto X), with the `fiscalInterimReport`
  capability and readiness requirement and the routed
  `HardwareHub.interimReport()`. The default implementation refuses, so drivers
  that cannot print it say so.
- `FiscalDeviceProfile`: payment codes, labels, operator and reference texts of
  a fiscal-register brand as data. `FiscalDeviceProfile.epsonFP` carries the
  values that were hard-coded in the Epson driver.
- `EMRCHPrintF`, a second fiscal driver for RCH Print!F / Onda RT registers
  (sale and daily close; refund, X report and settlement are refused). Written
  from public, non-official sources and not yet tested on a real register.
- `EpsonFiscalDevice` prints the X report and accepts a profile.
- `MockFiscalDevice` counts daily closes and X reports.

### Changed

- Preview fixtures (`FloorTable.previewMix`, `KitchenLine.preview(_:)`,
  `MenuItem.previewList`, `CustomerPoints.previewList`,
  `Reservation.previewSera` and their companions) move from debug-only
  package API in the `*UI` targets to public API in the matching `*Testing`
  products, so host apps and tests can reuse them in any build configuration.
  The `*UI` targets depend on their `*Testing` product for previews only.

### Fixed

- The manifest uses the Swift 6 language mode instead of the invalid `6.3`
  value, so the package builds with a Swift 6.3 toolchain as documented.
- README local-development path keeps the `easymanager-pos` package identity.

## [0.1.0] - 2026-08-24

### Added

- One root `EasyManagerKit` Swift package with focused foundation, feature,
  SwiftUI, hardware/fiscal adapter, and testing products.
- Backend-neutral feature-owned models, failures, observation values, and
  persistence seams.
- Feature-owned Checkout payment/fiscal ports and Order Taking printing port.
- Public consumer fixtures, package architecture checks, DocC generation, and a
  consolidated release gate.

### Changed

- This is a clean-slate first release. It intentionally provides no source or
  behavioral compatibility with the repository's pre-release local packages.
- Floor Plan and Inventory products use the concise names `EMFloorPlan` and
  `EMInventory`.
- SwiftUI presentation is distributed separately from headless feature engines.
- Epson XML encoding is owned by `EMEpsonEPOS`, not `EMMoney`.
- The private EasyManager app has not yet migrated to this public package API;
  app migration is explicitly outside the 0.1.0 release.

### Removed

- Supabase/EMCore adapters from public feature products.
- Speculative portal integrations from the public distribution; they now live
  under `Incubator/Integrations`.
- All compatibility promises for the pre-0.1 local package layout.

[Unreleased]: https://github.com/samuelesegrini/easymanager-pos/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/samuelesegrini/easymanager-pos/compare/v0.2.0...v1.0.0
[0.2.0]: https://github.com/samuelesegrini/easymanager-pos/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/samuelesegrini/easymanager-pos/releases/tag/v0.1.0
