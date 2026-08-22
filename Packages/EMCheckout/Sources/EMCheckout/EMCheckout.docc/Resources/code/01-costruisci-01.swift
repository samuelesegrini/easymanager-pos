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
        // La vista pronta all'uso: la costruiamo fra un passo.
        Text("Cassa")
    }
}
