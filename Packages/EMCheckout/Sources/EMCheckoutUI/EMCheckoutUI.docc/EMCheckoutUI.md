# ``EMCheckoutUI``

SwiftUI presentation for an `EMCheckout` engine supplied by the application.

## Overview

The UI product renders checkout state and operator actions without constructing
live persistence or device adapters. Compose a `CheckoutModel` in the
application boundary, then pass it to ``CheckoutView``.

```swift
import EMCheckout
import EMCheckoutUI

CheckoutView(model: checkoutModel)
```

## Topics

### Checkout screen

- ``CheckoutView``
- ``CheckoutCustomerDisplayView``
