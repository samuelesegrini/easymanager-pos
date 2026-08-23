import SwiftUI
import EMCheckout
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney

struct CassaSchermo: View {
    let conti: any CheckoutOrderDataStore
    let incassi: any CheckoutCashierAdjustmentDataStore
    let fedelta: any CheckoutLoyaltyDataStore
    let ordine: Order
    let cassiere: Staff
    let fiscal: any FiscalDevice
    let terminal: (any PaymentDevice)?

    var body: some View {
        // La vista pronta all'uso: la costruiamo fra un passo.
        Text("Cassa")
    }
}
