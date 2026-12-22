import EMCheckoutFiscalIT
import EMECR17
import EMEpsonEPOS
import EMFiscalIT
import EMHardwareKit
import EMMoney
import EMOrderTakingHardware
import EMRCHPrintF

let hub = HardwareHub()
let payment = Money(cents: 1_250)
let checkoutAuthorizer = HardwareCheckoutPaymentAuthorizer(hub: hub)
let orderPrinter = HardwareOrderPrinter(hub: hub)

_ = checkoutAuthorizer
_ = orderPrinter
_ = FiscalDeviceProfile.epsonFP
_ = RCHFiscalDevice(host: "192.0.2.1").capabilities
_ = ECR17PaymentDevice(configuration: ECR17Configuration(host: "192.0.2.2", terminalID: "1")).capabilities
print(payment.formatted())
