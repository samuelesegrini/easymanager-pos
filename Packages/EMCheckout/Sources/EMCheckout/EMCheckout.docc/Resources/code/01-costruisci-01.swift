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
        // La vista pronta all'uso: la costruiamo fra un passo.
        Text("Cassa")
    }
}
