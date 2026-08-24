# ``EMOrderTaking``

Build, deliver, and route restaurant orders through backend-neutral contracts.

## Overview

`EMOrderTaking` owns menu, price-list, draft, order, and durable-delivery
vocabulary. ``OrderDraft`` protects in-progress edits, while
``OrderSubmissionService`` coordinates durable delivery and optional production
printing. Consumers provide ``OrderDelivering`` and ``OrderPrinting`` adapters.

SwiftUI, HardwareHub translation, and deterministic stores are separate
products: `EMOrderTakingUI`, `EMOrderTakingHardware`, and
`EMOrderTakingTesting`.

## Topics

### Menu and pricing

- ``MenuItem``
- ``MenuItem/Variant``
- ``MenuCategory``
- ``VATRate``
- ``PriceList``
- ``PriceListItem``
- ``Allergen``

### Draft and order

- ``OrderDraft``
- ``Order``
- ``OrderLine``
- ``OrderLineStatus``
- ``OrderChannel``

### Durable delivery

- ``OrderDelivering``
- ``OrderSubmissionIntent``
- ``OrderSubmissionReceipt``
- ``DeliveryOutcome``
- ``OrderSubmissionService``
- ``OrderSubmissionOutcome``
- ``OrderSubmissionError``

### Production printing

- ``OrderPrinting``
- ``OrderPrintTicket``
- ``OrderPrintBuilder``
- ``OrderPrintFailure``

### Data boundary

- ``OrderTakingDataFailure``
- ``OrderCatalogSnapshot``
- ``OrderCatalogData``
- ``OrderSessionData``
- ``OrderTakingStores``
