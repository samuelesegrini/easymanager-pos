import SwiftUI
import EMCheckout
import EMCore
import EMHardwareKit
import EMFiscalIT
import EMMoney

struct CassaSchermo: View {
    let client: SupabaseClient
    let ordine: Order
    let cassiere: Staff
    let fiscal: any FiscalDevice
    let terminal: (any PaymentDevice)?

    var body: some View {
        // CheckoutView costruisce il proprio CheckoutModel e lo carica in `.task`.
        CheckoutView(client: client, orderId: ordine.id, staffId: cassiere.id,
                     fiscal: fiscal, terminal: terminal)
    }
}
