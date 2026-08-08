import SwiftUI
import EMCheckout
import EMCore
import EMHardwareKit

struct CassaSchermo: View {
    let client: SupabaseClient
    let ordine: Order
    let cassiere: Staff
    let fiscal: any FiscalRegister
    let terminal: (any PaymentTerminal)?

    var body: some View {
        // CheckoutView costruisce il proprio CheckoutModel e lo carica in `.task`.
        CheckoutView(client: client, orderId: ordine.id, staffId: cassiere.id,
                     fiscal: fiscal, terminal: terminal)
    }
}
