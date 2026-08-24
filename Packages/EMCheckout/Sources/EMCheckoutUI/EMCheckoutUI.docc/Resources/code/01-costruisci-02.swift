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
    let fiscal: any CheckoutFiscalIssuing
    let terminal: (any CheckoutPaymentAuthorizing)?

    var body: some View {
        // CheckoutView riceve un modello già costruito e lo carica in `.task`.
        CheckoutView(model: CheckoutModel(
            orderId: ordine.id,
            staffId: cassiere.id,
            orders: conti,
            checkout: incassi,
            loyalty: fedelta,
            fiscal: fiscal,
            terminal: terminal
        ))
    }
}
