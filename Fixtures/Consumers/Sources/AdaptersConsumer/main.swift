import EMCheckoutFiscalIT
import EMEpsonEPOS
import EMFiscalIT
import EMHardwareKit
import EMMoney
import EMOrderTakingHardware

let hub = HardwareHub()
let payment = Money(cents: 1_250)
let checkoutAuthorizer = HardwareCheckoutPaymentAuthorizer(hub: hub)
let orderPrinter = HardwareOrderPrinter(hub: hub)

_ = checkoutAuthorizer
_ = orderPrinter
print(payment.formatted())
